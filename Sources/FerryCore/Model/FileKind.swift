import Foundation

public enum FileKind: Int, CaseIterable, Sendable {
    case folder, image, video, audio, document, app, archive, other

    public var title: String {
        switch self {
        case .folder: "Folders"
        case .image: "Images"
        case .video: "Videos"
        case .audio: "Audio"
        case .document: "Documents"
        case .app: "Apps"
        case .archive: "Archives"
        case .other: "Other"
        }
    }

    private static let extensions: [FileKind: String] = [
        .image: "jpg jpeg png gif webp heic heif avif bmp dng tif tiff svg raw",
        .video: "mp4 mov mkv webm 3gp avi m4v ts",
        .audio: "mp3 m4a aac wav ogg opus flac amr mid",
        .document: "pdf txt md doc docx xls xlsx ppt pptx csv rtf html xml json epub odt",
        .app: "apk apks xapk aab",
        .archive: "zip rar 7z tar gz tgz bz2 xz",
    ]
    private static let byExtension: [String: FileKind] = extensions.reduce(into: [:]) { map, e in
        for x in e.value.split(separator: " ") { map[String(x)] = e.key }
    }

    init(name: String) {
        self = Self.byExtension[(name as NSString).pathExtension.lowercased()] ?? .other
    }
}

extension RemoteFile {
    public var kind: FileKind { isDirectory ? .folder : FileKind(name: name) }
}
