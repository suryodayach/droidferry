import SwiftUI

struct PathBar: View {
    let browser: BrowserModel

    var body: some View {
        let root = browser.root
        let parts = browser.path.dropFirst(root.count).split(separator: "/").map(String.init)
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 4) {
                Button(root == BrowserModel.home ? "Internal Storage" : "SD Card") { browser.go(root) }
                ForEach(Array(parts.enumerated()), id: \.offset) { i, part in
                    Image(systemName: "chevron.right").font(.caption2).foregroundStyle(.tertiary)
                    Button(part) { browser.go(root + "/" + parts[...i].joined(separator: "/")) }
                }
            }.buttonStyle(.plain).font(.callout).padding(.horizontal, 12).padding(.vertical, 7)
        }.fixedSize(horizontal: false, vertical: true)
    }
}
