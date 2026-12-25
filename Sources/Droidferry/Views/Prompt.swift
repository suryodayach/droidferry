import AppKit

@MainActor
enum Prompt {
    /// Shows a dialog from async code. Opening one straight from a task would hold
    /// up the main queue, and running transfers with it, until it is answered.
    static func later<T: Sendable>(_ show: @escaping @MainActor () -> T) async -> T {
        await withCheckedContinuation { c in
            RunLoop.main.perform(inModes: [.common]) { MainActor.assumeIsolated { c.resume(returning: show()) } }
        }
    }

    /// Returns the index of the button clicked.
    static func choose(_ title: String, detail: String, buttons: [String], destructive: Bool = false, accessory: NSView? = nil) -> Int {
        let a = NSAlert()
        a.messageText = title
        a.informativeText = detail
        buttons.forEach { a.addButton(withTitle: $0) }
        if destructive { a.alertStyle = .critical; a.buttons[0].hasDestructiveAction = true }
        if let accessory { a.accessoryView = accessory; a.window.initialFirstResponder = accessory }
        NSApp.activate(ignoringOtherApps: true)
        return a.runModal().rawValue - NSApplication.ModalResponse.alertFirstButtonReturn.rawValue
    }

    static func confirm(_ title: String, detail: String, button: String, destructive: Bool = false) -> Bool {
        choose(title, detail: detail, buttons: [button, "Cancel"], destructive: destructive) == 0
    }

    static func text(_ title: String, value: String, button: String) -> String? {
        let field = NSTextField(string: value)
        field.frame = NSRect(x: 0, y: 0, width: 280, height: 24)
        guard choose(title, detail: "", buttons: [button, "Cancel"], accessory: field) == 0 else { return nil }
        return field.stringValue
    }

    static func conflict(_ names: [String]) -> ConflictChoice {
        let title = names.count == 1 ? "“\(names[0])” is already on the phone" : "\(names.count) of these items are already on the phone"
        let list = names.count == 1 ? "" : names.prefix(5).joined(separator: "\n") + (names.count > 5 ? "\n…" : "")
        switch choose(title, detail: list, buttons: ["Keep Both", "Replace", "Skip"]) {
        case 0: return .keepBoth
        case 1: return .replace
        default: return .skip
        }
    }
}
