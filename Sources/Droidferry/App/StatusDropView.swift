import AppKit

/// Sits over the menu bar button to take both clicks and dropped files.
final class StatusDropView: NSView {
    var onClick: () -> Void = {}
    var onDrop: ([URL]) -> Void = { _ in }

    override init(frame: NSRect) { super.init(frame: frame); registerForDraggedTypes([.fileURL]) }
    required init?(coder: NSCoder) { fatalError() }

    private func highlight(_ on: Bool) { (superview as? NSStatusBarButton)?.highlight(on) }
    override func mouseDown(with event: NSEvent) { onClick() }
    override func draggingEntered(_ s: NSDraggingInfo) -> NSDragOperation { highlight(true); return .copy }
    override func draggingExited(_ s: NSDraggingInfo?) { highlight(false) }
    override func draggingEnded(_ s: NSDraggingInfo) { highlight(false) }
    override func performDragOperation(_ s: NSDraggingInfo) -> Bool {
        let urls = s.draggingPasteboard.fileURLs
        guard !urls.isEmpty else { return false }
        DispatchQueue.main.async { self.onDrop(urls) }
        return true
    }
}
