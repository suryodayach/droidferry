import CoreGraphics
import Foundation
import ImageIO

/// A decoded picture. CGImage is immutable, so it is safe to pass around.
public struct Thumbnail: @unchecked Sendable {
    public let image: CGImage
}

extension ADB {
    /// Maps file names in a folder to the ids Android's media library gave them.
    public func mediaIDs(_ serial: String, directory: String) async throws -> [String: Int] {
        let dir = directory.hasPrefix("/sdcard") ? "/storage/emulated/0" + directory.dropFirst("/sdcard".count) : directory
        let filter = "_data LIKE '" + dir.replacingOccurrences(of: "'", with: "''", options: .literal) + "/%'"
        let out = try await check(serial, "content query --uri content://media/external/file --projection _id:_data --where \(Parse.quote(filter))", timeout: 60)
        return Parse.mediaIDs(out, directory: dir)
    }

    /// Fetches the smallest thing that can show a photo or video, cheapest first.
    public func thumbnail(_ serial: String, _ file: RemoteFile, maxPixel: Int,
                          mediaID: @Sendable () async -> Int?) async throws -> Thumbnail? {
        let kind = file.kind
        guard kind == .image || kind == .video else { return nil }
        let path = Parse.quote(file.path)
        if kind == .image {
            if file.size <= 3_000_000 {
                return Self.decode(try await read(serial, "cat \(path)"), maxPixel: maxPixel)
            }
            // Camera photos carry a small preview near the start of the file.
            if let t = Self.decode(try await read(serial, "head -c 262144 \(path)"), maxPixel: maxPixel, embeddedOnly: true) { return t }
        }
        if let id = await mediaID(), let t = Self.decode(try await read(serial, Self.libraryThumbnail(id, kind)), maxPixel: maxPixel) { return t }
        guard kind == .image, file.size <= 40_000_000 else { return nil }
        return Self.decode(try await read(serial, "cat \(path)"), maxPixel: maxPixel)
    }

    private func read(_ serial: String, _ script: String) async throws -> Data {
        try await ProcessRunner.run(executable, ["-s", serial, "shell", "-T", script], timeout: 30).output
    }

    /// Reads Android's saved thumbnail, or asks it to make one (Android 10 and later).
    private static func libraryThumbnail(_ id: Int, _ kind: FileKind) -> String {
        let (folder, type) = kind == .video ? ("Movies", "video") : ("Pictures", "images")
        let saved = "/storage/emulated/0/\(folder)/.thumbnails/\(id).jpg"
        return "if [ -s \(saved) ]; then cat \(saved); else content read --uri content://media/external/\(type)/media/\(id)/thumbnail 2>/dev/null; fi"
    }

    static func decode(_ data: Data, maxPixel: Int, embeddedOnly: Bool = false) -> Thumbnail? {
        guard !data.isEmpty, let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: !embeddedOnly,
            kCGImageSourceCreateThumbnailFromImageIfAbsent: !embeddedOnly,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel,
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary),
              max(image.width, image.height) >= (embeddedOnly ? 160 : 1) else { return nil }
        return Thumbnail(image: image)
    }
}
