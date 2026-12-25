import FerryCore
import SwiftUI

struct StatusBar: View {
    @Bindable var browser: BrowserModel

    var body: some View {
        HStack(spacing: 8) {
            Text(summary)
            if browser.isLoading { ProgressView().controlSize(.mini) }
            Spacer()
            if browser.viewMode == .grid {
                Image(systemName: "photo").imageScale(.small)
                Slider(value: $browser.iconSize, in: 80...240).controlSize(.mini).frame(width: 110).accessibilityLabel("Icon size")
                Image(systemName: "photo").imageScale(.large)
            }
        }
        .font(.caption).foregroundStyle(.secondary).padding(.horizontal, 12).frame(height: 26)
    }

    private var summary: String {
        let count = browser.visibleCount, picked = browser.selected
        guard !picked.isEmpty else { return count == 1 ? "1 item" : "\(count.formatted()) items" }
        let size = picked.reduce(0) { $0 + ($1.isDirectory ? 0 : $1.size) }
        return "\(picked.count.formatted()) of \(count.formatted()) selected" + (size > 0 ? ", \(size.formatted(.byteCount(style: .file)))" : "")
    }
}
