import AppKit
import Combine
@preconcurrency import ColorSync

struct OutputMode: Equatable {
    let id: Int32
    let width, height, pixelWidth, pixelHeight: Int
    let flags: UInt32
    let hz: Double

    var is50Hz: Bool { abs(hz - 50) < 0.001 }

    func matchesFormat(of other: Self) -> Bool {
        let formatFlags = UInt32(kDisplayModeInterlacedFlag | kDisplayModeStretchedFlag)
        return width == other.width && height == other.height &&
            pixelWidth == other.pixelWidth && pixelHeight == other.pixelHeight &&
            (flags & formatFlags) == (other.flags & formatFlags)
    }

}

extension OutputMode {
    init(_ mode: CGDisplayMode) {
        id = mode.ioDisplayModeID
        width = mode.width
        height = mode.height
        pixelWidth = mode.pixelWidth
        pixelHeight = mode.pixelHeight
        flags = mode.ioFlags
        hz = mode.refreshRate
    }
}

struct DisplayReading: Identifiable {
    let id: CGDirectDisplayID
    let name: String
    let builtIn, main, active, asleep, inMirrorSet: Bool
    let mirrors: CGDirectDisplayID
    let bounds: CGRect
    let mode: OutputMode?
    let mode50: OutputMode?

    var isLynx: Bool {
        !builtIn && Self.matchesLynxName(name)
    }

    static func matchesLynxName(_ name: String) -> Bool {
        name.range(of: #"\b(?:lynx[\s-]*)?chd[\s-]*1802\b"#, options: [.regularExpression, .caseInsensitive]) != nil
    }

    var extended: Bool { active && !asleep && !main && !inMirrorSet && mirrors == 0 }

    var role: String {
        if asleep { return "Asleep" }
        if mirrors != 0 { return "Mirrored" }
        if inMirrorSet { return "Mirror source" }
        if !active { return "Inactive" }
        return main ? "Main display" : "Extended"
    }
    var pixels: String { mode.map { "\($0.pixelWidth) × \($0.pixelHeight)" } ?? "Unavailable" }
    var workspace: String { mode.map { "\($0.width) × \($0.height)" } ?? "Unavailable" }
    var frequency: String {
        guard let hz = mode?.hz, hz > 0 else { return "Unreported" }
        return hz.formatted(.number.precision(.fractionLength(0...3))) + " Hz"
    }
}

enum OutputChange: Equatable {
    case restore(detach: [CGDirectDisplayID], newMain: CGDirectDisplayID?, x: Int32, y: Int32)
    case rate(OutputMode)
    case mirror(source: CGDirectDisplayID)
    case separate(x: Int32, y: Int32)
    case main([Placement])
}

struct Placement: Equatable {
    let id: CGDirectDisplayID
    let x, y: Int32
}

struct Arrangement {
    let title: String
    let change: OutputChange
}

extension DisplayReading {
    func change(in displays: [DisplayReading]) -> OutputChange? {
        guard isLynx, !asleep else { return nil }
        if extended {
            guard mode?.is50Hz != true, let mode50 else { return nil }
            return .rate(mode50)
        }
        let others = displays.filter { $0.id != id && !$0.asleep }
        // When the converter is primary, the two-display desk has exactly one operator screen.
        let operatorScreen = main && others.count == 1 ? others.first : others.first(where: { $0.main })
        guard let operatorScreen, operatorScreen.active || operatorScreen.mirrors == id,
              active || inMirrorSet || mirrors != 0 else { return nil }
        var detach = displays.filter { $0.mirrors == id }.map(\.id)
        if mirrors != 0 { detach.append(id) }
        guard !inMirrorSet || !detach.isEmpty else { return nil }
        let x = main ? operatorScreen.bounds.width : operatorScreen.bounds.maxX
        guard x > 0, let right = Int32(exactly: x) else { return nil }
        return .restore(detach: detach.sorted(), newMain: main ? operatorScreen.id : nil, x: right, y: 0)
    }
}

extension DisplayReading {
    // The Lynx keeps its own two actions and is never offered as a mirror source.
    func arrangements(in displays: [DisplayReading]) -> [Arrangement] {
        guard !isLynx, !asleep else { return [] }
        let others = displays.filter { $0.id != id && $0.active && !$0.asleep && $0.mirrors == 0 }
        if mirrors != 0 {
            guard let edge = others.map(\.bounds.maxX).max(), let x = Int32(exactly: edge) else { return [] }
            return [Arrangement(title: "Use As Separate Display", change: .separate(x: x, y: 0))]
        }
        guard active else { return [] }
        var options: [Arrangement] = []
        if !main {
            // Quartz makes the display at the origin the main display. Mirrors follow their source.
            let moved = ([self] + others).compactMap { display -> Placement? in
                guard let x = Int32(exactly: display.bounds.minX - bounds.minX),
                      let y = Int32(exactly: display.bounds.minY - bounds.minY) else { return nil }
                return Placement(id: display.id, x: x, y: y)
            }
            if moved.count == others.count + 1 {
                options.append(Arrangement(title: "Make Main Display", change: .main(moved)))
            }
        }
        if !inMirrorSet {
            options += others.filter { !$0.isLynx }.map {
                Arrangement(title: "Mirror \($0.name)", change: .mirror(source: $0.id))
            }
        }
        return options
    }
}

@MainActor
final class DisplayInventory: ObservableObject {
    @Published private var onlineReadings: [DisplayReading]? = nil
    var readings: [DisplayReading] { onlineReadings ?? [] }
    var readFailed: Bool { onlineReadings == nil }
    @Published private(set) var message: String?
    private(set) var messageID: CGDirectDisplayID?
    @Published private(set) var applying = false

    private let read: @MainActor () throws -> [DisplayReading]
    private let write: (CGDirectDisplayID, OutputChange) throws -> Void

    private(set) var hasSeenLynx: Bool
    private let rememberLynx: () -> Void

    convenience init() {
        let key = "hasSeenLynx" as CFString
        let saved = CFPreferencesCopyValue(key, kCFPreferencesCurrentApplication,
                                           kCFPreferencesCurrentUser, kCFPreferencesCurrentHost) as? Bool
        self.init(read: SystemDisplays.read, write: SystemDisplays.apply, hasSeenLynx: saved == true) {
            CFPreferencesSetValue(key, kCFBooleanTrue, kCFPreferencesCurrentApplication,
                                  kCFPreferencesCurrentUser, kCFPreferencesCurrentHost)
            CFPreferencesSynchronize(kCFPreferencesCurrentApplication, kCFPreferencesCurrentUser, kCFPreferencesCurrentHost)
        }
    }

    init(read: @escaping @MainActor () throws -> [DisplayReading],
         write: @escaping (CGDirectDisplayID, OutputChange) throws -> Void,
         hasSeenLynx: Bool = false, rememberLynx: @escaping () -> Void = {}) {
        self.read = read
        self.write = write
        self.hasSeenLynx = hasSeenLynx
        self.rememberLynx = rememberLynx
    }

    var outputs: [DisplayReading] { readings.filter(\.isLynx) }

    var menuBarTitle: AnyPublisher<String, Never> {
        $onlineReadings.map { readings in
            guard let readings else { return "Lynx unavailable" }
            let outputs = readings.filter(\.isLynx)
            guard let output = outputs.first else { return "Lynx offline" }
            guard outputs.count == 1 else { return "\(outputs.count) Lynx outputs" }
            guard output.extended else { return "Lynx " + output.role.lowercased() }
            guard let rate = output.mode?.hz, rate > 0 else { return "Lynx rate unknown" }
            return "Lynx " + output.frequency
        }.removeDuplicates().eraseToAnyPublisher()
    }

    func refresh() {
        do {
            let previousIDs = readings.map(\.id)
            let online = try read()
            if !hasSeenLynx && online.contains(where: \.isLynx) {
                hasSeenLynx = true
                rememberLynx()
            }
            onlineReadings = online
            if previousIDs != online.map(\.id) { message = nil }
        } catch {
            onlineReadings = nil
            message = nil
        }
    }

    func apply(_ change: OutputChange, to id: CGDirectDisplayID) async {
        guard !applying else { return }
        applying = true
        defer { applying = false }
        refresh()
        messageID = id
        guard offers(change, to: id) else {
            message = "The display setup changed. Check the current output before trying again."
            return
        }
        do {
            message = nil
            try write(id, change)
            for _ in 0..<6 {
                refresh()
                if confirms(change, on: id) { return }
                try await Task.sleep(for: .milliseconds(250))
            }
            refresh()
            message = "macOS has not confirmed the requested output. Check the reading or open Display Settings."
        } catch {
            refresh()
            message = error.localizedDescription
        }
    }

    private func offers(_ change: OutputChange, to id: CGDirectDisplayID) -> Bool {
        guard let display = readings.first(where: { $0.id == id }) else { return false }
        switch change {
        case .restore, .rate:
            return outputs.count == 1 && display.change(in: readings) == change
        case .mirror, .separate, .main:
            return display.arrangements(in: readings).contains { $0.change == change }
        }
    }

    private func confirms(_ change: OutputChange, on id: CGDirectDisplayID) -> Bool {
        guard let current = readings.first(where: { $0.id == id }) else { return false }
        switch change {
        case .restore:
            return outputs.count == 1 && current.extended
        case .rate(let requested):
            guard outputs.count == 1, current.extended, let mode = current.mode else { return false }
            return mode.is50Hz && mode.matchesFormat(of: requested)
        case .mirror(let source):
            return current.mirrors == source
        case .separate:
            return current.mirrors == 0 && current.active
        case .main:
            return current.main
        }
    }
}

enum SystemDisplays {
    struct Failure: LocalizedError {
        let errorDescription: String?
        init(_ text: String) { errorDescription = text }
    }

    private static func check(_ result: CGError) throws {
        guard result == .success else {
            throw Failure("macOS could not complete the display request (\(result.rawValue)).")
        }
    }

    private static func modes(_ id: CGDirectDisplayID) -> [CGDisplayMode] {
        let options = [kCGDisplayShowDuplicateLowResolutionModes as String: true] as CFDictionary
        return CGDisplayCopyAllDisplayModes(id, options) as? [CGDisplayMode] ?? []
    }

    @MainActor static func read() throws -> [DisplayReading] {
        var count: UInt32 = 0
        try check(CGGetOnlineDisplayList(0, nil, &count))
        var ids = [CGDirectDisplayID](repeating: 0, count: Int(max(count, 1)))
        try check(CGGetOnlineDisplayList(UInt32(ids.count), &ids, &count))
        let screens = NSScreen.screens
        return ids.prefix(Int(count)).map { id in
            let screen = screens.first {
                ($0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value == id
            }
            let builtIn = CGDisplayIsBuiltin(id) != 0
            let names = [screen?.localizedName, builtIn ? nil : deviceName(id)].compactMap { $0 }
            let name = names.first(where: DisplayReading.matchesLynxName) ?? names.first ?? (builtIn ? "Built-in display" : "Display \(id)")
            let current = CGDisplayCopyDisplayMode(id).map(OutputMode.init)
            let candidate: OutputMode?
            if !builtIn, DisplayReading.matchesLynxName(name), let current, !current.is50Hz {
                candidate = modes(id).lazy.map(OutputMode.init).first { $0.is50Hz && $0.matchesFormat(of: current) }
            } else {
                candidate = nil
            }
            return DisplayReading(id: id, name: name, builtIn: builtIn, main: CGDisplayIsMain(id) != 0,
                                  active: CGDisplayIsActive(id) != 0, asleep: CGDisplayIsAsleep(id) != 0,
                                  inMirrorSet: CGDisplayIsInMirrorSet(id) != 0, mirrors: CGDisplayMirrorsDisplay(id),
                                  bounds: CGDisplayBounds(id), mode: current, mode50: candidate)
        }.sorted { ($0.main ? 0 : 1, $0.id) < ($1.main ? 0 : 1, $1.id) }
    }

    // A mirror can have its own Quartz ID without a separate NSScreen.
    private static func deviceName(_ id: CGDirectDisplayID) -> String? {
        guard let uuid = CGDisplayCreateUUIDFromDisplayID(id)?.takeRetainedValue(),
              let info = ColorSyncDeviceCopyDeviceInfo(kColorSyncDisplayDeviceClass.takeUnretainedValue(), uuid)?
                .takeRetainedValue() as? [String: Any] else { return nil }
        return info[kColorSyncDeviceDescription.takeUnretainedValue() as String] as? String
    }

    static func apply(_ id: CGDirectDisplayID, _ change: OutputChange) throws {
        var configuration: CGDisplayConfigRef?
        try check(CGBeginDisplayConfiguration(&configuration))
        guard let config = configuration else { throw Failure("macOS could not start the display change.") }
        do {
            switch change {
            case .restore(let detach, let newMain, let x, let y):
                for member in detach {
                    try check(CGConfigureDisplayMirrorOfDisplay(config, member, kCGNullDirectDisplay))
                }
                if let newMain { try check(CGConfigureDisplayOrigin(config, newMain, 0, 0)) }
                try check(CGConfigureDisplayOrigin(config, id, x, y))
            case .rate(let requested):
                guard let mode = modes(id).first(where: { OutputMode($0) == requested }) else {
                    throw Failure("The 50 Hz mode is no longer available.")
                }
                try check(CGConfigureDisplayWithDisplayMode(config, id, mode, nil))
            case .mirror(let source):
                try check(CGConfigureDisplayMirrorOfDisplay(config, id, source))
            case .separate(let x, let y):
                try check(CGConfigureDisplayMirrorOfDisplay(config, id, kCGNullDirectDisplay))
                try check(CGConfigureDisplayOrigin(config, id, x, y))
            case .main(let placements):
                for place in placements {
                    try check(CGConfigureDisplayOrigin(config, place.id, place.x, place.y))
                }
            }
        } catch {
            CGCancelDisplayConfiguration(config)
            throw error
        }
        try check(CGCompleteDisplayConfiguration(config, .forSession))
    }
}
