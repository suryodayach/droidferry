import AppKit
import CryptoKit
import QuickLookUI

/// Temporary copies of phone files that were opened or previewed.
enum PreviewFiles {
    private static var root: URL { FileManager.default.temporaryDirectory.appendingPathComponent("org.droidferry.preview") }

    /// Each version of a file gets its own folder, so it keeps its real name.
    static func url(for item: RemoteItem) throws -> URL {
        let id = "\(item.serial)|\(item.file.path)|\(item.file.size)|\(item.file.modified.timeIntervalSince1970)"
        let hash = SHA256.hash(data: Data(id.utf8)).prefix(12).map { String(format: "%02x", $0) }.joined()
        let dir = root.appendingPathComponent(hash)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent(item.file.name)
    }

    /// Called at launch rather than on quit, so other apps can keep files open.
    static func clear() { try? FileManager.default.removeItem(at: root) }
}

/// Feeds the system Quick Look panel.
@MainActor
final class PreviewController: NSObject, @preconcurrency QLPreviewPanelDataSource {
    private var urls: [URL] = []
    var isVisible: Bool { QLPreviewPanel.sharedPreviewPanelExists() && QLPreviewPanel.shared().isVisible }

    func show(_ urls: [URL]) {
        self.urls = urls
        guard let panel = QLPreviewPanel.shared() else { return }
        panel.makeKeyAndOrderFront(nil)
        if panel.dataSource === self { panel.reloadData() }
    }
    func close() { QLPreviewPanel.shared().orderOut(nil) }
    func attach(_ p: QLPreviewPanel) { p.dataSource = self; p.reloadData() }
    func detach(_ p: QLPreviewPanel) { p.dataSource = nil }

    func numberOfPreviewItems(in p: QLPreviewPanel!) -> Int { urls.count }
    func previewPanel(_ p: QLPreviewPanel!, previewItemAt i: Int) -> (any QLPreviewItem)! { urls[i] as NSURL }
}

/// Quick Look asks the key window's responders who controls the panel.
final class BrowserWindow: NSWindow {
    weak var preview: PreviewController?
    override func acceptsPreviewPanelControl(_ p: QLPreviewPanel!) -> Bool { MainActor.assumeIsolated { preview != nil } }
    override func beginPreviewPanelControl(_ p: QLPreviewPanel!) { MainActor.assumeIsolated { preview?.attach(p) } }
    override func endPreviewPanelControl(_ p: QLPreviewPanel!) { MainActor.assumeIsolated { preview?.detach(p) } }
}
