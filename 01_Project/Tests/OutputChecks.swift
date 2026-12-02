import AppKit

// This driver never calls the WindowServer configuration APIs.
@MainActor
final class SimulatedDesk {
    var mirrored = true
    var rate = 60.0
    var supports50 = true
    var connected = true
    var duplicate = false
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
        let inventory = DisplayInventory(read: desk.read, write: desk.apply) { remembered += 1 }
        inventory.refresh()
        precondition(!inventory.hasSeenLynx && remembered == 0 && inventory.readings.count == 1)
        desk.connected = true
        inventory.refresh()
        let restore = inventory.outputs[0].change(in: inventory.readings)!
        precondition(desk.writeCount == 0)
        await inventory.apply(restore, to: 2)
        precondition(inventory.outputs[0].extended && desk.rate == 60 && inventory.message == nil)
        let rateChange = inventory.outputs[0].change(in: inventory.readings)!
        await inventory.apply(rateChange, to: 2)
        precondition(inventory.outputs[0].mode?.is50Hz == true && inventory.message == nil)
        precondition(inventory.outputs[0].change(in: inventory.readings) == nil)
        await inventory.apply(rateChange, to: 2)
        precondition(desk.writeCount == 2)

        desk.rate = 59.94
        desk.supports50 = false
        inventory.refresh()
        precondition(inventory.outputs[0].change(in: inventory.readings) == nil)
        await inventory.apply(rateChange, to: 2)
        desk.supports50 = true
        desk.duplicate = true
        await inventory.apply(rateChange, to: 2)
        desk.connected = false
        await inventory.apply(rateChange, to: 2)
        precondition(desk.writeCount == 2 && inventory.outputs.isEmpty)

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
        print("Passed restore, 50 Hz, stale request, unsupported mode, duplicate output, disconnect and format checks.")
    }
}
#endif
