import AppKit
import Combine
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let inventory = DisplayInventory()
    private var window: NSWindow?
    private let readoutPreference = "showLynxInMenuBar"
    private var readoutItem: NSStatusItem?
    private var readoutSubscription: AnyCancellable?

    func applicationDidFinishLaunching(_ notification: Notification) {
        buildMenu()
        let panel = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 400, height: 390),
                             styleMask: [.titled, .closable, .resizable, .miniaturizable],
                             backing: .buffered, defer: false)
        panel.title = "Mac Display Information"
        panel.isReleasedWhenClosed = false
        panel.minSize = NSSize(width: 350, height: 360)
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        let content = NSHostingView(rootView: DisplayPanel(inventory: inventory))
        content.sizingOptions = []
        panel.contentView = content
        panel.setContentSize(NSSize(width: 400, height: 390))
        if !panel.setFrameUsingName("DisplayPanel"), let desktop = NSScreen.screens.first?.visibleFrame {
            panel.setFrameTopLeftPoint(NSPoint(x: desktop.minX + 24, y: desktop.maxY - 24))
        }
        if let visible = panel.screen?.visibleFrame, panel.frame.height > visible.height {
            panel.setContentSize(NSSize(width: min(panel.frame.width, visible.width), height: 390))
            panel.setFrameTopLeftPoint(NSPoint(x: visible.minX + 24, y: visible.maxY - 24))
        }
        panel.setFrameAutosaveName("DisplayPanel")
        window = panel
        refresh()
        updateReadout()
        NotificationCenter.default.addObserver(self, selector: #selector(refresh),
            name: NSApplication.didChangeScreenParametersNotification, object: nil)
        CGDisplayRegisterReconfigurationCallback(displayChanged, nil)
        showPanel()
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        window?.level = .normal
        refresh()
    }

    func applicationDidResignActive(_ notification: Notification) {
        // Keep the panel with desktop items while another app is in use.
        window?.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) + 1)
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showPanel()
        return false
    }

    func applicationWillTerminate(_ notification: Notification) {
        CGDisplayRemoveReconfigurationCallback(displayChanged, nil)
        NotificationCenter.default.removeObserver(self)
    }

    @objc func refresh() { inventory.refresh() }

    @objc private func toggleReadout(_ sender: NSMenuItem) {
        UserDefaults.standard.set(readoutItem == nil, forKey: readoutPreference)
        updateReadout()
        sender.state = readoutItem == nil ? .off : .on
    }

    private func updateReadout() {
        guard UserDefaults.standard.bool(forKey: readoutPreference) else {
            readoutSubscription = nil
            if let readoutItem { NSStatusBar.system.removeStatusItem(readoutItem) }
            readoutItem = nil
            return
        }
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        readoutItem = item
        guard let button = item.button else { return }
        button.target = self
        button.action = #selector(showPanel)
        button.toolTip = "Show Display Panel"
        readoutSubscription = inventory.menuBarTitle.sink { title in
            button.title = title
            button.setAccessibilityLabel("\(title), Show Display Panel")
        }
    }

    @objc private func showPanel() {
        window?.level = .normal
        if window?.isMiniaturized == true { window?.deminiaturize(nil) }
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    private func buildMenu() {
        let bar = NSMenu()
        let appMenu = NSMenu()
        let appItem = NSMenuItem()
        appItem.submenu = appMenu
        bar.addItem(appItem)
        appMenu.addItem(withTitle: "Quit Mac Display Information", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")

        let view = NSMenu(title: "View")
        let viewItem = NSMenuItem()
        viewItem.submenu = view
        bar.addItem(viewItem)
        for (title, action, key) in [("Show Display Panel", #selector(showPanel), "1"),
                                      ("Refresh Displays", #selector(refresh), "r")] {
            view.addItem(withTitle: title, action: action, keyEquivalent: key).target = self
        }
        let toggle = view.addItem(withTitle: "Show Lynx in Menu Bar", action: #selector(toggleReadout(_:)), keyEquivalent: "")
        toggle.target = self
        toggle.state = UserDefaults.standard.bool(forKey: readoutPreference) ? .on : .off
        view.addItem(withTitle: "Close Window", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        NSApp.mainMenu = bar
    }
}

private let displayChanged: CGDisplayReconfigurationCallBack = { _, flags, _ in
    guard !flags.contains(.beginConfigurationFlag) else { return }
    Task { @MainActor in (NSApp.delegate as? AppDelegate)?.refresh() }
}

let application = NSApplication.shared
let delegate = AppDelegate()
application.setActivationPolicy(.regular)
application.delegate = delegate
application.run()
