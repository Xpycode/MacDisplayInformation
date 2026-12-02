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
                                if let message = inventory.message {
                                    Text(message).font(.callout)
                                }
                            }
                        } else if inventory.readings.isEmpty {
                            Text("macOS hasn’t reported any online displays.")
                        }
                        ForEach(inventory.readings.filter { !$0.isLynx || inventory.outputs.count > 1 }) { display in
                            displayCard {
                                Label(display.name, systemImage: display.builtIn ? "laptopcomputer" : "display")
                                    .font(.headline)
                                Text("\(display.role) · \(display.pixels) · \(display.frequency)")
                                Text("Looks like \(display.workspace)").foregroundStyle(.secondary)
                            }
                            .accessibilityElement(children: .combine)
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
