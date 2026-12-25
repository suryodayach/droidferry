import AppKit
import FerryCore

/// Loads pictures for photos and videos, a few at a time, newest request first
/// so whatever has just scrolled into view wins. Kept in memory only.
@MainActor
final class ThumbnailLoader {
    static let maxPixel = 480
    private let cache = NSCache<NSString, NSImage>()
    /// A busy phone can fail once, so each file gets a second try.
    private var failures: [String: Int] = [:]
    private var ids: [String: Task<[String: Int], Never>] = [:]
    private var slots = 4
    private var waiting: [(id: UUID, resume: CheckedContinuation<Bool, Never>)] = []
    private let devices: DeviceStore

    init(devices: DeviceStore) { self.devices = devices; cache.totalCostLimit = 200 << 20 }

    /// Forgets phone-specific state when the phone changes or a folder is refreshed.
    func reset() { failures = [:]; ids = [:] }

    /// New files in a folder have ids the earlier lookup did not include.
    func forgetIDs(_ serial: String, _ dir: String) { ids[serial + dir] = nil }

    private func key(_ i: RemoteItem) -> String { "\(i.serial)|\(i.file.path)|\(i.file.size)|\(i.file.modified.timeIntervalSince1970)" }
    func cached(_ i: RemoteItem) -> NSImage? { cache.object(forKey: key(i) as NSString) }

    func load(_ item: RemoteItem) async -> NSImage? {
        guard item.file.kind == .image || item.file.kind == .video else { return nil }
        let key = key(item)
        if let hit = cached(item) { return hit }
        guard failures[key, default: 0] < 2, let adb = devices.adb, await acquire() else { return nil }
        defer { release() }
        if let hit = cached(item) { return hit }
        let dir = (item.file.path as NSString).deletingLastPathComponent
        do {
            let t = try await adb.thumbnail(item.serial, item.file, maxPixel: Self.maxPixel) { [weak self] in
                await self?.mediaID(item, dir, adb)
            }
            guard let image = t?.image else { failures[key, default: 0] += 1; return nil }
            let picture = NSImage(cgImage: image, size: NSSize(width: image.width, height: image.height))
            cache.setObject(picture, forKey: key as NSString, cost: image.bytesPerRow * image.height)
            return picture
        } catch { return nil }
    }

    /// One media library lookup per folder, shared by every file in it.
    private func mediaID(_ item: RemoteItem, _ dir: String, _ adb: ADB) async -> Int? {
        let key = item.serial + dir
        let task = ids[key] ?? Task { (try? await adb.mediaIDs(item.serial, directory: dir)) ?? [:] }
        ids[key] = task
        return await task.value[item.file.name]
    }

    /// Waits for a free slot. Returns false if the request was cancelled first.
    private func acquire() async -> Bool {
        if Task.isCancelled { return false }
        if slots > 0 { slots -= 1; return true }
        let id = UUID()
        return await withTaskCancellationHandler {
            await withCheckedContinuation { c in
                if Task.isCancelled { c.resume(returning: false) } else { waiting.append((id, c)) }
            }
        } onCancel: {
            Task { @MainActor in
                if let i = self.waiting.firstIndex(where: { $0.id == id }) { self.waiting.remove(at: i).resume.resume(returning: false) }
            }
        }
    }

    private func release() {
        if let next = waiting.popLast() { next.resume.resume(returning: true) } else { slots += 1 }
    }
}
