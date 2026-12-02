import AppKit
import SwiftUI

struct DisplayPanel: View {
    @ObservedObject var inventory: DisplayInventory
    @State private var settingsError = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Label(inventory.hasSeenLynx ? "Ingest output" : "Displays", systemImage: "display.2")
                        .font(.system(size: 24, weight: .semibold))
                    if inventory.readFailed {
                        Text("Display information is unavailable. Press Command-R to try again.")
                    } else {
                        if inventory.hasSeenLynx {
                            displayCard {
                                Text("Lynx CHD1802").font(.headline)
                                if inventory.outputs.count > 1 {
                                    Text("Multiple Lynx outputs are online. Choose the intended display in Display Settings.")
                                } else if let output = inventory.outputs.first {
                                    outputDetails(output)
                                } else {
                                    Text("Not detected").font(.title2.weight(.medium))
                                    Text("Open Control Center → Screen Mirroring. Select Lynx CHD1802 and choose to extend the desktop.")
                                        .foregroundStyle(.secondary)
                                }
                                if let message = inventory.message, !messageInCard {
                                    Text(message).font(.callout)
                                }
                            }
                        } else if inventory.readings.isEmpty {
                            Text("macOS hasn’t reported any online displays.")
                        }
                        ForEach(cards) { display in
                            displayCard {
                                VStack(alignment: .leading, spacing: 10) {
                                    Label(display.name, systemImage: display.builtIn ? "laptopcomputer" : "display")
                                        .font(.headline)
                                    Text("\(display.role) · \(display.pixels) · \(display.frequency)")
                                    Text("Looks like \(display.workspace)").foregroundStyle(.secondary)
                                }
                                .accessibilityElement(children: .combine)
                                arrangementControls(display)
                                if let message = inventory.message, inventory.messageID == display.id {
                                    Text(message).font(.callout)
                                }
                            }
                        }
                        if let message = inventory.message, !inventory.hasSeenLynx, !messageInCard {
                            Text(message).font(.callout)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(20)
            }
            Divider()
            PanelButton("Open Display Settings…") {
                let pane = URL(string: "x-apple.systempreferences:com.apple.Displays-Settings.extension")!
                settingsError = !NSWorkspace.shared.open(pane)
            }
            .fixedSize()
            .padding(.horizontal, 20)
            .padding(.vertical, 10)
            if settingsError {
                Text("Open System Settings and choose Displays.").padding(.horizontal, 20)
            }
        }
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private var cards: [DisplayReading] {
        inventory.readings.filter { !$0.isLynx || inventory.outputs.count > 1 }
    }

    private var messageInCard: Bool { cards.contains { $0.id == inventory.messageID } }

    @ViewBuilder private func arrangementControls(_ display: DisplayReading) -> some View {
        let options = display.arrangements(in: inventory.readings)
        if !options.isEmpty {
            if inventory.applying {
                Text("Checking displays…").font(.callout)
            } else {
                let mirrors = options.filter { if case .mirror = $0.change { true } else { false } }
                let buttons = mirrors.count > 1 ? options.filter { option in
                    if case .mirror = option.change { false } else { true }
                } : options
                let controls = Group {
                    ForEach(buttons, id: \.title) { option in
                        PanelButton(option.title) { apply(option, to: display) }.fixedSize()
                    }
                    if mirrors.count > 1 {
                        PanelMenu(title: "Mirror", items: mirrors.map { option in
                            (String(option.title.dropFirst("Mirror ".count)), { apply(option, to: display) })
                        })
                        .fixedSize()
                    }
                }
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 8) { controls }
                    VStack(alignment: .leading, spacing: 8) { controls }
                }
            }
        }
    }

    private func apply(_ option: Arrangement, to display: DisplayReading) {
        Task { await inventory.apply(option.change, to: display.id) }
    }

    private func displayCard<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10, content: content)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(15)
            .background(.background, in: RoundedRectangle(cornerRadius: 10))
            .overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(.quaternary) }
    }

    @ViewBuilder private func outputDetails(_ output: DisplayReading) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(output.frequency)
                .font(.system(size: 27, weight: .semibold)).monospacedDigit()
                .accessibilityLabel("HDMI refresh rate: \(output.frequency)")
            Text(output.role).font(.headline).foregroundStyle(.secondary)
        }
        Text("\(output.pixels) pixels · Looks like \(output.workspace)")
            .font(.callout).foregroundStyle(.secondary)
        if inventory.applying {
            Text("Checking output…").font(.callout)
        } else if let change = output.change(in: inventory.readings) {
            PanelButton(output.extended ? "Set to 50 Hz" : "Restore second display") {
                Task { await inventory.apply(change, to: output.id) }
            }
            .fixedSize()
        } else if output.extended, output.mode == nil {
            Text("macOS has not reported the current display mode.").font(.callout)
        } else if output.extended, output.mode?.is50Hz != true {
            Text("macOS offers no matching 50 Hz mode at this resolution and scaling.")
                .font(.callout).foregroundStyle(.secondary)
        } else if !output.extended {
            Text("Select the Lynx in Control Center → Screen Mirroring and choose to extend the desktop.")
                .font(.callout).foregroundStyle(.secondary)
        }
    }
}

private struct PanelButton: NSViewRepresentable {
    let title: String
    let action: () -> Void

    init(_ title: String, action: @escaping () -> Void) {
        self.title = title
        self.action = action
    }

    @MainActor
    final class Coordinator: NSObject {
        var action: () -> Void
        init(action: @escaping () -> Void) { self.action = action }
        @objc func invokeButton() { action() }
    }

    func makeCoordinator() -> Coordinator { Coordinator(action: action) }

    func makeNSView(context: Context) -> NSButton {
        let button = NSButton(title: title, target: context.coordinator, action: #selector(Coordinator.invokeButton))
        button.bezelStyle = .rounded
        return button
    }

    func updateNSView(_ button: NSButton, context: Context) {
        button.title = title
        context.coordinator.action = action
    }
}

private struct PanelMenu: NSViewRepresentable {
    let title: String
    let items: [(title: String, action: () -> Void)]

    @MainActor
    final class Coordinator: NSObject {
        var actions: [() -> Void] = []
        @objc func choose(_ sender: NSMenuItem) {
            if actions.indices.contains(sender.tag) { actions[sender.tag]() }
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> NSPopUpButton {
        let button = NSPopUpButton(frame: .zero, pullsDown: true)
        button.bezelStyle = .rounded
        return button
    }

    func updateNSView(_ button: NSPopUpButton, context: Context) {
        context.coordinator.actions = items.map(\.action)
        button.removeAllItems()
        button.addItem(withTitle: title)
        for (index, item) in items.enumerated() {
            let entry = NSMenuItem(title: item.title, action: #selector(Coordinator.choose(_:)), keyEquivalent: "")
            entry.target = context.coordinator
            entry.tag = index
            button.menu?.addItem(entry)
        }
    }
}
