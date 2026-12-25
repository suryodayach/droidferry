import AppKit
import FerryCore

/// The menu bar. File commands follow the current selection.
@MainActor
final class MainMenu: NSObject, NSMenuItemValidation {
    let menu = NSMenu()
    private let model: AppModel
    private var enabled: [NSMenuItem: () -> Bool] = [:]
    private var checked: [NSMenuItem: () -> Bool] = [:]

    init(_ model: AppModel) {
        self.model = model
        super.init()
        let b = model.browser
        let one = { b.selected.count == 1 }, some = { !b.selection.isEmpty }, ready = { model.devices.connection != nil }
        add("Droidferry", [system("About Droidferry", #selector(NSApplication.orderFrontStandardAboutPanel(_:)), ""), .separator(),
                           system("Hide Droidferry", #selector(NSApplication.hide(_:)), "h"), system("Quit Droidferry", #selector(NSApplication.terminate(_:)), "q")])
        add("File", [item("New Folder…", "N", ready) { model.newFolder() },
                     item("Send Files to Phone…", "o", ready) { model.pickAndUpload() }, .separator(),
                     item("Open", "\r", one) { if let f = b.selected.first { model.open(f) } },
                     item("Quick Look", "y", { model.preview.isVisible || some() }) { model.togglePreview() },
                     item("Save to Mac Downloads", "s", some) { model.saveToDownloads(b.selected) },
                     item("Save to…", "S", some) { model.chooseAndSave(b.selected) }, .separator(),
                     item("Rename…", "", one) { if let f = b.selected.first { model.rename(f) } },
                     item("Delete…", "\u{8}", some) { model.delete(b.selected) }, .separator(),
                     system("Close Window", #selector(NSWindow.performClose(_:)), "w")])
        add("Edit", [system("Cut", #selector(NSText.cut(_:)), "x"), system("Copy", #selector(NSText.copy(_:)), "c"),
                     system("Paste", #selector(NSText.paste(_:)), "v"), system("Select All", #selector(NSText.selectAll(_:)), "a")])
        let sort = submenu("Sort By", Arrangement.Sort.allCases.map { s in
            item(s.title, "", checked: { b.arrangement.sort == s }) { b.arrangement.sort = s }
        } + [.separator(), item("Ascending", "", checked: { b.arrangement.ascending }) { b.arrangement.ascending = true },
             item("Descending", "", checked: { !b.arrangement.ascending }) { b.arrangement.ascending = false }])
        let group = submenu("Group By", Arrangement.Group.allCases.map { g in
            item(g.title, "", checked: { b.arrangement.group == g }) { b.arrangement.group = g }
        })
        add("View", [item("as List", "1", checked: { b.viewMode == .list }) { b.viewMode = .list },
                     item("as Grid", "2", checked: { b.viewMode == .grid }) { b.viewMode = .grid }, .separator(), sort, group, .separator(),
                     item("Show Hidden Files", ".", checked: { b.showHidden }) { b.showHidden.toggle() },
                     item("Refresh", "r", ready) { model.refresh() }])
        add("Go", [item("Back", "[", { !b.history.isEmpty }) { b.back() },
                   item("Enclosing Folder", "\u{F700}", { b.parent != nil }) { b.up() }])
        add("Window", [system("Minimize", #selector(NSWindow.performMiniaturize(_:)), "m")])
    }

    private func add(_ title: String, _ items: [NSMenuItem]) { menu.addItem(submenu(title, items)) }
    private func submenu(_ title: String, _ items: [NSMenuItem]) -> NSMenuItem {
        let top = NSMenuItem(title: title, action: nil, keyEquivalent: ""), m = NSMenu(title: title)
        items.forEach(m.addItem)
        top.submenu = m
        return top
    }
    private func system(_ title: String, _ action: Selector, _ key: String) -> NSMenuItem { NSMenuItem(title: title, action: action, keyEquivalent: key) }
    private func item(_ title: String, _ key: String, _ isEnabled: @escaping () -> Bool = { true }, checked isOn: (() -> Bool)? = nil, run: @escaping () -> Void) -> NSMenuItem {
        let i = NSMenuItem(title: title, action: #selector(runItem(_:)), keyEquivalent: key)
        i.target = self
        i.representedObject = run
        enabled[i] = isEnabled
        checked[i] = isOn
        return i
    }

    @objc private func runItem(_ i: NSMenuItem) { (i.representedObject as? () -> Void)?() }
    func validateMenuItem(_ i: NSMenuItem) -> Bool {
        if let isOn = checked[i] { i.state = isOn() ? .on : .off }
        // While a dialog is open or text is being edited, ⌘⌫ and ⌘↑ belong to the text.
        if NSApp.modalWindow != nil { return false }
        // Nothing here should act on files behind a sheet or another window.
        if !model.preview.isVisible || i.keyEquivalent != "y" {
            guard let window = NSApp.keyWindow as? BrowserWindow, window.attachedSheet == nil else { return false }
        }
        if NSApp.keyWindow?.firstResponder is NSTextView, ["\u{8}", "\u{F700}", "\r"].contains(i.keyEquivalent) { return false }
        return enabled[i]?() ?? true
    }
}

extension Arrangement.Sort {
    var title: String {
        switch self { case .name: "Name"; case .date: "Date Modified"; case .size: "Size"; case .kind: "Kind" }
    }
}

extension Arrangement.Group {
    var title: String {
        switch self { case .none: "None"; case .kind: "Kind"; case .date: "Date"; case .size: "Size" }
    }
}
