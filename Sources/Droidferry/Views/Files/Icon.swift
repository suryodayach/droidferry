import AppKit
import FerryCore
import SwiftUI
import UniformTypeIdentifiers

enum Icon {
    static func type(_ f: RemoteFile) -> UTType {
        f.isDirectory ? .folder : UTType(filenameExtension: (f.name as NSString).pathExtension) ?? .data
    }
    @MainActor static func image(_ f: RemoteFile) -> NSImage { NSWorkspace.shared.icon(for: type(f)) }
}

/// A photo or video's picture, with its file icon until that arrives.
struct ThumbnailView: View {
    let item: RemoteItem
    let loader: ThumbnailLoader
    @State private var picture: NSImage?

    var body: some View {
        Group {
            if let p = picture ?? loader.cached(item) { Image(nsImage: p).resizable().scaledToFill() }
            else { Image(nsImage: Icon.image(item.file)).resizable().scaledToFit() }
        }
        .task(id: item) { picture = await loader.load(item) }
    }
}
