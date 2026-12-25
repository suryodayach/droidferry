import AppKit
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    let model = AppModel()
    private var menu: MainMenu!
    private var statusItem: NSStatusItem!
    private let popover = NSPopover()
    private var window: NSWindow?
    private var clickMonitor: Any?

    func applicationDidFinishLaunching(_ n: Notification) {
        menu = MainMenu(model); NSApp.mainMenu = menu.menu
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = statusItem.button {
            button.image = NSImage(systemSymbolName: "arrow.up.arrow.down.circle", accessibilityDescription: "Droidferry")
            let drop = StatusDropView(frame: button.bounds)
            drop.autoresizingMask = [.width, .height]
            drop.onClick = { [weak self] in self?.togglePopover() }
            drop.onDrop = { [weak self] urls in self?.model.quickSend(urls); self?.showPopover() }
            button.addSubview(drop)
            // The overlay takes mouse clicks. This is for VoiceOver and the keyboard.
            button.target = self
            button.action = #selector(togglePopover)
        }
        popover.behavior = .applicationDefined
        popover.contentViewController = NSHostingController(rootView: MenuPanel(
            model: model, openBrowser: { [weak self] in self?.closePopover(); self?.showBrowser() },
            openGuide: { [weak self] in self?.closePopover(); self?.showBrowser(); self?.model.showGuide = true }))
        model.start()
        showBrowser()
    }

    @objc private func togglePopover() { popover.isShown ? closePopover() : showPopover() }

    private func showPopover() {
        guard !popover.isShown, let button = statusItem.button else { return }
        model.refreshRecents()
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        // Not a transient popover: that would close in the middle of a drag out.
        clickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            Task { @MainActor in self?.closePopover() }
        }
    }

    private func closePopover() {
        popover.performClose(nil)
        if let m = clickMonitor { NSEvent.removeMonitor(m); clickMonitor = nil }
    }

    func showBrowser() {
        if window == nil {
            let host = NSHostingController(rootView: BrowserView(model: model))
            host.sceneBridgingOptions = [.toolbars, .title]
            let w = BrowserWindow(contentViewController: host)
            w.preview = model.preview
            w.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
            w.setContentSize(NSSize(width: 1040, height: 660))
            w.isReleasedWhenClosed = false
            // SwiftUI leaves "Untitled" until a phone name replaces it.
            w.title = "Droidferry"
            w.delegate = self
            w.center()
            w.setFrameAutosaveName("Browser")
            window = w
        }
        NSApp.setActivationPolicy(.regular)
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func windowWillClose(_ n: Notification) { NSApp.setActivationPolicy(.accessory) }
    func applicationShouldHandleReopen(_ s: NSApplication, hasVisibleWindows: Bool) -> Bool { showBrowser(); return true }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if model.transfers.activeCount > 0 {
            guard Prompt.confirm("Quit and stop transfers?", detail: "Unfinished files will be removed.", button: "Quit") else { return .terminateCancel }
        }
        Task { await model.shutDown(); sender.reply(toApplicationShouldTerminate: true) }
        return .terminateLater
    }
}
