import FerryCore
import Foundation

/// Remembers uploads in progress, so anything left on a phone that was unplugged
/// can be tidied up the next time it connects.
@MainActor
final class PartialLog {
    private let defaults: UserDefaults
    private static let key = "unfinishedUploads"
    /// Uploads running right now, whose files must be left alone.
    private var live: Set<UnfinishedUpload> = []
    init(defaults: UserDefaults) { self.defaults = defaults }

    private var all: [String: [UnfinishedUpload]] {
        get { defaults.data(forKey: Self.key).flatMap { try? JSONDecoder().decode([String: [UnfinishedUpload]].self, from: $0) } ?? [:] }
        set { defaults.set(try? JSONEncoder().encode(newValue), forKey: Self.key) }
    }

    func unfinished(_ serial: String) -> [UnfinishedUpload] { (all[serial] ?? []).filter { !live.contains($0) } }
    func begin(_ u: UnfinishedUpload, _ serial: String) {
        live.insert(u)
        if all[serial]?.contains(u) != true { all[serial, default: []].append(u) }
    }
    func end(_ u: UnfinishedUpload, _ serial: String, complete: Bool) {
        live.remove(u)
        if complete { remove([u], serial) }
    }
    func remove(_ done: [UnfinishedUpload], _ serial: String) {
        let left = (all[serial] ?? []).filter { !done.contains($0) }
        all[serial] = left.isEmpty ? nil : left
    }
}
