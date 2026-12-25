import AppKit
import FerryCore
import SwiftUI

/// AppKit's table, because SwiftUI's cannot drag out promised files reliably.
struct FileListView: NSViewRepresentable {
    let model: AppModel
    let sections: [FileSection]
    let selection: Set<String>
    let arrangement: Arrangement

    func makeCoordinator() -> Coordinator { Coordinator(model) }

    func makeNSView(context: Context) -> NSScrollView {
        let c = context.coordinator, t = Table()
        for (sort, title, width) in [(Arrangement.Sort.name, "Name", 320.0), (.date, "Modified", 170.0), (.size, "Size", 80.0), (.kind, "Kind", 90.0)] {
            let col = NSTableColumn(identifier: .init(sort.rawValue))
            col.title = title; col.width = width; col.minWidth = 60
            col.sortDescriptorPrototype = NSSortDescriptor(key: sort.rawValue, ascending: sort == .name || sort == .kind)
            t.addTableColumn(col)
        }
        t.columnAutoresizingStyle = .firstColumnOnlyAutoresizingStyle
        t.allowsMultipleSelection = true
        t.usesAlternatingRowBackgroundColors = true
        t.floatsGroupRows = true
        t.rowHeight = 24
        t.style = .fullWidth
        t.dataSource = c; t.delegate = c
        t.target = c; t.doubleAction = #selector(Coordinator.openRow)
        t.registerForDraggedTypes([.fileURL])
        t.setDraggingSourceOperationMask(.copy, forLocal: false)
        t.setDraggingSourceOperationMask([], forLocal: true)
        t.setAccessibilityLabel("Phone files")
        let menu = NSMenu(); menu.delegate = c.actions; t.menu = menu
        t.actions = c.actions
        c.table = t
        let s = NSScrollView(); s.documentView = t; s.hasVerticalScroller = true
        return s
    }

    func updateNSView(_ v: NSScrollView, context: Context) { context.coordinator.update(sections, selection, arrangement) }

    final class Table: NSTableView {
        weak var actions: FileActions?
        override func keyDown(with e: NSEvent) { if actions?.key(e) != true { super.keyDown(with: e) } }
    }

    @MainActor
    final class Coordinator: NSObject, NSTableViewDataSource, NSTableViewDelegate {
        private enum Row {
            case header(String), file(RemoteFile)
            var file: RemoteFile? { if case .file(let f) = self { f } else { nil } }
        }
        let model: AppModel
        let actions: FileActions
        weak var table: Table?
        private var sections: [FileSection] = []
        private var rows: [Row] = []
        private var updating = false

        init(_ m: AppModel) {
            model = m
            actions = FileActions(m)
            super.init()
            actions.targets = { [weak self] in self?.clicked ?? [] }
        }

        func update(_ new: [FileSection], _ selection: Set<String>, _ a: Arrangement) {
            guard let table else { return }
            updating = true
            defer { updating = false }
            if table.sortDescriptors.first?.key != a.sort.rawValue || table.sortDescriptors.first?.ascending != a.ascending {
                table.sortDescriptors = [NSSortDescriptor(key: a.sort.rawValue, ascending: a.ascending)]
            }
            if new != sections {
                sections = new
                rows = new.flatMap { s in (s.title.map { [Row.header("\($0)  \(s.files.count)")] } ?? []) + s.files.map(Row.file) }
                table.reloadData()
            }
            let wanted = IndexSet(rows.indices.filter { rows[$0].file.map { selection.contains($0.path) } ?? false })
            if wanted != table.selectedRowIndexes { table.selectRowIndexes(wanted, byExtendingSelection: false) }
        }

        private func file(_ row: Int) -> RemoteFile? { rows.indices.contains(row) ? rows[row].file : nil }

        private var clicked: [RemoteFile] {
            guard let table, let f = file(table.clickedRow) else { return [] }
            if table.selectedRowIndexes.contains(table.clickedRow) { return table.selectedRowIndexes.compactMap(file) }
            model.browser.selection = [f.path]
            return [f]
        }

        func numberOfRows(in t: NSTableView) -> Int { rows.count }
        func tableView(_ t: NSTableView, isGroupRow row: Int) -> Bool { file(row) == nil }
        func tableView(_ t: NSTableView, shouldSelectRow row: Int) -> Bool { file(row) != nil }

        func tableView(_ t: NSTableView, sortDescriptorsDidChange old: [NSSortDescriptor]) {
            guard !updating, let d = t.sortDescriptors.first, let sort = d.key.flatMap(Arrangement.Sort.init) else { return }
            model.browser.arrangement.sort = sort
            model.browser.arrangement.ascending = d.ascending
        }

        func tableView(_ t: NSTableView, viewFor col: NSTableColumn?, row: Int) -> NSView? {
            guard case .file(let f) = rows[row] else {
                guard case .header(let title) = rows[row] else { return nil }
                let cell = makeCell(.init("header"), in: t, icon: false)
                cell.textField?.stringValue = title
                cell.textField?.font = .systemFont(ofSize: NSFont.smallSystemFontSize, weight: .semibold)
                return cell
            }
            guard let col, let sort = Arrangement.Sort(rawValue: col.identifier.rawValue) else { return nil }
            let cell = makeCell(col.identifier, in: t, icon: sort == .name)
            switch sort {
            case .name: cell.textField?.stringValue = f.name; cell.imageView?.image = Icon.image(f)
            case .size: cell.textField?.stringValue = f.isDirectory ? "—" : f.size.formatted(.byteCount(style: .file))
            case .date: cell.textField?.stringValue = f.modified.formatted(date: .abbreviated, time: .shortened)
            case .kind: cell.textField?.stringValue = f.kind.itemTitle
            }
            return cell
        }

        private func makeCell(_ id: NSUserInterfaceItemIdentifier, in t: NSTableView, icon: Bool) -> NSTableCellView {
            if let old = t.makeView(withIdentifier: id, owner: nil) as? NSTableCellView { return old }
            let cell = NSTableCellView(), text = NSTextField(labelWithString: "")
            cell.identifier = id
            text.lineBreakMode = .byTruncatingMiddle
            text.translatesAutoresizingMaskIntoConstraints = false
            cell.addSubview(text); cell.textField = text
            var lead = cell.leadingAnchor
            if icon {
                let image = NSImageView()
                image.translatesAutoresizingMaskIntoConstraints = false
                cell.addSubview(image); cell.imageView = image
                NSLayoutConstraint.activate([image.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 4),
                                             image.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
                                             image.widthAnchor.constraint(equalToConstant: 18), image.heightAnchor.constraint(equalToConstant: 18)])
                lead = image.trailingAnchor
            } else { text.textColor = .secondaryLabelColor }
            NSLayoutConstraint.activate([text.leadingAnchor.constraint(equalTo: lead, constant: 6),
                                         text.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -4),
                                         text.centerYAnchor.constraint(equalTo: cell.centerYAnchor)])
            return cell
        }

        func tableViewSelectionDidChange(_ n: Notification) {
            guard !updating, let table else { return }
            model.browser.selection = Set(table.selectedRowIndexes.compactMap { file($0)?.path })
        }

        @objc func openRow() { if let t = table, let f = file(t.clickedRow) { model.open(f) } }

        func tableView(_ t: NSTableView, pasteboardWriterForRow row: Int) -> NSPasteboardWriting? { file(row).flatMap(actions.promise) }

        func tableView(_ t: NSTableView, validateDrop info: NSDraggingInfo, proposedRow row: Int, proposedDropOperation op: NSTableView.DropOperation) -> NSDragOperation {
            if !(op == .on && file(row)?.isDirectory == true) { t.setDropRow(-1, dropOperation: .on) }
            return .copy
        }

        func tableView(_ t: NSTableView, acceptDrop info: NSDraggingInfo, row: Int, dropOperation op: NSTableView.DropOperation) -> Bool {
            actions.drop(info, on: file(row).flatMap { $0.isDirectory ? $0 : nil })
        }
    }
}

extension FileKind {
    var itemTitle: String {
        switch self {
        case .folder: "Folder"
        case .image: "Image"
        case .video: "Video"
        case .audio: "Audio"
        case .document: "Document"
        case .app: "App"
        case .archive: "Archive"
        case .other: "File"
        }
    }
}
