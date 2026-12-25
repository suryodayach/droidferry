import AppKit
import FerryCore

/// The right-click menu, keys and drops shared by the list and the grid.
@MainActor
final class FileActions: NSObject, NSMenuDelegate {
    let model: AppModel
    var targets: () -> [RemoteFile] = { [] }
    init(_ m: AppModel) { model = m }

    func key(_ e: NSEvent) -> Bool {
        let cmd = e.modifierFlags.contains(.command), selected = model.browser.selected
        switch (e.keyCode, cmd) {
        case (36, false), (125, true): if selected.count == 1 { model.open(selected[0]) }; return true
        case (49, false): model.togglePreview(); return true
        default: return false
        }
    }

    /// Returns first, so Finder is not stuck waiting behind a dialog.
    func drop(_ info: NSDraggingInfo, on folder: RemoteFile?) -> Bool {
        let urls = info.draggingPasteboard.fileURLs, dir = folder?.path ?? model.browser.path
        guard !urls.isEmpty else { return false }
        DispatchQueue.main.async { self.model.upload(urls, to: dir) }
        return true
    }

    func promise(_ f: RemoteFile) -> NSPasteboardWriting? { model.browser.item(f).map { FilePromise.make($0, model: model) } }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let files = targets(), model = model, phone = model.devices.connection
        func add(_ title: String, _ run: @escaping () -> Void) {
            let i = NSMenuItem(title: title, action: #selector(runItem(_:)), keyEquivalent: "")
            i.target = self; i.representedObject = {
                // The phone may have been swapped while the menu was open.
                if let phone, model.isCurrent(phone) { run() }
            }
            menu.addItem(i)
        }
        if files.isEmpty {
            add("New Folder…") { model.newFolder() }
            add("Refresh") { model.refresh() }
            return
        }
        if files.count == 1 { add("Open") { model.open(files[0]) } }
        if files.contains(where: { !$0.isDirectory }) { add("Quick Look") { model.togglePreview() } }
        add("Save to Mac Downloads") { model.saveToDownloads(files) }
        add("Save to…") { model.chooseAndSave(files) }
        menu.addItem(.separator())
        if files.count == 1 { add("Rename…") { model.rename(files[0]) } }
        add("Copy Path") {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(files.map(\.path).joined(separator: "\n"), forType: .string)
        }
        menu.addItem(.separator())
        add("Delete…") { model.delete(files) }
    }

    @objc private func runItem(_ i: NSMenuItem) { (i.representedObject as? () -> Void)?() }
}

extension NSPasteboard {
    var fileURLs: [URL] {
        readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
    }
}
