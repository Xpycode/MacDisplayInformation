import AppKit

// This driver never calls the WindowServer configuration APIs.
@MainActor
final class SimulatedDesk {
    var mirrored = true
    var rate = 60.0
    var supports50 = true
    var connected = true
    var duplicate = false
    var failRead = false
    var writeCount = 0

    static func mode(_ hz: Double, flags: UInt32 = 0) -> OutputMode {
        OutputMode(id: hz == 50 ? 50 : 60, width: 1920, height: 1080,
                   pixelWidth: 1920, pixelHeight: 1080, flags: flags, hz: hz)
    }

    func read() -> [DisplayReading] {
        let bounds = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        let monitor = DisplayReading(id: 1, name: "Operator monitor", builtIn: false, main: true,
                                    active: true, asleep: false, inMirrorSet: mirrored && connected,
                                    mirrors: 0, bounds: bounds, mode: Self.mode(60), mode50: nil)
        guard connected else { return [monitor] }
        let targets: [CGDirectDisplayID] = duplicate ? [2, 3] : [2]
        return [monitor] + targets.map { id in
            DisplayReading(id: id, name: "Lynx CHD1802", builtIn: false, main: false,
                           active: !mirrored, asleep: false, inMirrorSet: mirrored, mirrors: mirrored ? 1 : 0,
                           bounds: bounds, mode: Self.mode(rate), mode50: supports50 ? Self.mode(50) : nil)
        }
    }

    func apply(_ id: CGDirectDisplayID, _ action: OutputChange) {
        precondition(id == 2)
        writeCount += 1
        switch action {
        case .restore(let detach, let newMain, let x, let y):
            precondition(detach == [2] && newMain == nil && x == 1920 && y == 0)
            mirrored = false
        case .rate(let mode):
            precondition(!mirrored && supports50)
            rate = mode.hz
        case .mirror, .separate, .main:
            preconditionFailure("The ingest desk fixture has no arrangement writer.")
        }
    }

    func inventory() -> DisplayInventory { DisplayInventory(read: read, write: apply) }
}

// Three ordinary displays plus an optional Lynx, with the arrangement rules Quartz applies.
@MainActor
final class SimulatedArrangement {
    struct Screen {
        let id: CGDirectDisplayID
        let name: String
        var x: CGFloat
        var mirrors: CGDirectDisplayID = 0
    }

    var screens = [Screen(id: 1, name: "Built-in display", x: 0),
                   Screen(id: 2, name: "Studio monitor", x: 1920),
                   Screen(id: 3, name: "Wall display", x: 3840),
                   Screen(id: 4, name: "Lynx CHD1802", x: 5760)]
    var writeCount = 0
    var ignoreWrites = false

    func read() -> [DisplayReading] {
        screens.map { screen in
            let source = screens.first { $0.id == screen.mirrors }
            let x = source?.x ?? screen.x
            return DisplayReading(id: screen.id, name: screen.name, builtIn: screen.id == 1,
                                  main: screen.mirrors == 0 && x == 0, active: screen.mirrors == 0, asleep: false,
                                  inMirrorSet: screen.mirrors != 0 || screens.contains { $0.mirrors == screen.id },
                                  mirrors: screen.mirrors, bounds: CGRect(x: x, y: 0, width: 1920, height: 1080),
                                  mode: SimulatedDesk.mode(60), mode50: nil)
        }
    }

    func apply(_ id: CGDirectDisplayID, _ change: OutputChange) {
        writeCount += 1
        guard !ignoreWrites, let index = screens.firstIndex(where: { $0.id == id }) else { return }
        switch change {
        case .mirror(let source):
            let wasMain = screens[index].x == 0
            screens[index].mirrors = source
            if wasMain, let shift = screens.first(where: { $0.id == source })?.x {
                for other in screens.indices where screens[other].mirrors == 0 { screens[other].x -= shift }
            }
        case .separate(let x, _):
            screens[index].mirrors = 0
            screens[index].x = CGFloat(x)
        case .main(let placements):
            for place in placements {
                screens[screens.firstIndex { $0.id == place.id }!].x = CGFloat(place.x)
            }
        case .restore, .rate:
            preconditionFailure("The arrangement fixture has no Lynx writer.")
        }
    }

    func inventory() -> DisplayInventory { DisplayInventory(read: read, write: apply) }
}

#if !UI_FIXTURE
@main
struct OutputChecks {
    @MainActor static func main() async {
        let desk = SimulatedDesk()
        desk.connected = false
        var remembered = 0
        let inventory = DisplayInventory(read: {
            if desk.failRead { throw SystemDisplays.Failure("Simulated read failure") }
            return desk.read()
        }, write: desk.apply) { remembered += 1 }
        var title = ""
        let subscription = inventory.menuBarTitle.sink { title = $0 }
        defer { subscription.cancel() }
        inventory.refresh()
        precondition(title == "Lynx offline")
        precondition(!inventory.hasSeenLynx && remembered == 0 && inventory.readings.count == 1)
        desk.connected = true
        inventory.refresh()
        precondition(title == "Lynx mirrored")
        let restore = inventory.outputs[0].change(in: inventory.readings)!
        precondition(desk.writeCount == 0)
        await inventory.apply(restore, to: 2)
        precondition(title == "Lynx 60 Hz")
        precondition(inventory.outputs[0].extended && desk.rate == 60 && inventory.message == nil)
        let rateChange = inventory.outputs[0].change(in: inventory.readings)!
        await inventory.apply(rateChange, to: 2)
        precondition(title == "Lynx 50 Hz")
        precondition(inventory.outputs[0].mode?.is50Hz == true && inventory.message == nil)
        precondition(inventory.outputs[0].change(in: inventory.readings) == nil)
        await inventory.apply(rateChange, to: 2)
        precondition(desk.writeCount == 2)

        desk.rate = 59.94
        desk.supports50 = false
        inventory.refresh()
        precondition(title == "Lynx " + inventory.outputs[0].frequency)
        desk.rate = 0
        inventory.refresh()
        precondition(title == "Lynx rate unknown")
        precondition(inventory.outputs[0].change(in: inventory.readings) == nil)
        await inventory.apply(rateChange, to: 2)
        desk.supports50 = true
        desk.duplicate = true
        await inventory.apply(rateChange, to: 2)
        precondition(title == "2 Lynx outputs")
        desk.failRead = true
        inventory.refresh()
        precondition(title == "Lynx unavailable")
        desk.failRead = false
        desk.connected = false
        await inventory.apply(rateChange, to: 2)
        precondition(desk.writeCount == 2 && inventory.outputs.isEmpty)
        precondition(title == "Lynx offline")

        precondition(inventory.hasSeenLynx && remembered == 1)
        let reopened = DisplayInventory(read: desk.read, write: desk.apply, hasSeenLynx: true)
        reopened.refresh()
        precondition(reopened.hasSeenLynx && reopened.outputs.isEmpty)
        precondition(!SimulatedDesk.mode(49.95).is50Hz)
        precondition(!SimulatedDesk.mode(0).is50Hz)
        precondition(!SimulatedDesk.mode(50, flags: UInt32(kDisplayModeInterlacedFlag))
            .matchesFormat(of: SimulatedDesk.mode(60)))
        precondition(!DisplayReading.matchesLynxName("Lynx CHD18020"))
        precondition(DisplayReading.matchesLynxName("LYNX CHD 1802"))

        let room = SimulatedArrangement()
        let arranged = room.inventory()
        arranged.refresh()
        func options(_ id: CGDirectDisplayID) -> [Arrangement] {
            arranged.readings.first { $0.id == id }!.arrangements(in: arranged.readings)
        }
        func reading(_ id: CGDirectDisplayID) -> DisplayReading { arranged.readings.first { $0.id == id }! }
        precondition(options(1).map(\.title) == ["Mirror Studio monitor", "Mirror Wall display"])
        precondition(options(3).map(\.title) == ["Make Main Display", "Mirror Built-in display", "Mirror Studio monitor"])
        precondition(options(4).isEmpty)

        let mirror = options(3)[1].change
        await arranged.apply(mirror, to: 3)
        precondition(reading(3).role == "Mirrored" && reading(1).role == "Mirror source" && arranged.message == nil)
        precondition(options(1).isEmpty)
        precondition(options(2).map(\.title) == ["Make Main Display", "Mirror Built-in display"])
        await arranged.apply(mirror, to: 3)
        precondition(room.writeCount == 1 && arranged.message != nil && arranged.messageID == 3)

        let separate = options(3)
        precondition(separate.map(\.title) == ["Use As Separate Display"])
        precondition(separate[0].change == .separate(x: 7680, y: 0))
        await arranged.apply(separate[0].change, to: 3)
        precondition(reading(3).extended && reading(3).bounds.minX == 7680 && arranged.message == nil)

        let makeMain = options(2)[0].change
        await arranged.apply(makeMain, to: 2)
        precondition(reading(2).main && !reading(1).main && reading(1).bounds.minX == -1920)
        precondition(reading(4).bounds.minX == 3840 && room.writeCount == 3)
        precondition(!options(2).contains { $0.title == "Make Main Display" })

        room.ignoreWrites = true
        await arranged.apply(options(1)[0].change, to: 1)
        precondition(room.writeCount == 4 && !reading(1).main && arranged.message?.contains("not confirmed") == true)
        print("Passed restore, 50 Hz, stale request, unsupported mode, duplicate output, disconnect and format checks.")
        print("Passed mirror, separate display, main display, stale arrangement and unconfirmed arrangement checks.")
    }
}
#endif
