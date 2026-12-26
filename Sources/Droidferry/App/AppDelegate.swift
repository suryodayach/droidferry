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
    /// The dialog for closing the window has already asked.
    private var quitConfirmed = false
    /// Files that arrived before launch finished: a drop on the Dock icon can also start the app.
    private var openedEarly: [URL]? = []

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
        if let early = openedEarly, !early.isEmpty { model.quickSend(early) }
        openedEarly = nil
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
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    /// Closing the window always asks, because the app goes on running without it.
    func windowShouldClose(_ sender: NSWindow) -> Bool {
        let detail = QuitPrompt.detail(transfers: model.transfers.activeCount, sawDebugging: model.devices.sawDebugging, closingWindow: true) ?? ""
        switch Prompt.choose(QuitPrompt.title, detail: detail, buttons: ["Quit", "Keep Running", "Cancel"]) {
        case 0:
            quitConfirmed = true
            // Terminating waits for transfers to stop, so the window closes first. It must not start
            // from a block on the main queue: shutting down runs there, and would never get its turn.
            NSApp.perform(#selector(NSApplication.terminate(_:)), with: nil, afterDelay: 0)
            return true
        case 1: return true
        default: return false
        }
    }

    /// Files dropped on the Dock icon. With the window closed, the menu bar panel shows the progress.
    func application(_ application: NSApplication, open urls: [URL]) {
        let files = urls.filter(\.isFileURL)
        guard openedEarly == nil else { openedEarly?.append(contentsOf: files); return }
        model.quickSend(files)
        if window?.isVisible != true { showPopover() }
    }

    func applicationShouldHandleReopen(_ s: NSApplication, hasVisibleWindows: Bool) -> Bool { showBrowser(); return true }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if !quitConfirmed, let detail = QuitPrompt.detail(transfers: model.transfers.activeCount, sawDebugging: model.devices.sawDebugging, closingWindow: false) {
            guard Prompt.confirm(QuitPrompt.title, detail: detail, button: "Quit") else { return .terminateCancel }
        }
        Task { await model.shutDown(); sender.reply(toApplicationShouldTerminate: true) }
        return .terminateLater
    }
}
