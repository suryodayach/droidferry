import FerryCore
import Foundation

enum ConflictChoice { case replace, keepBoth, skip }

/// What to call each file on the phone, given the names already in use there.
struct UploadPlan: Equatable {
    let url: URL
    let name: String
    let replace: Bool

    /// `taken` holds lowercased names, since phone storage ignores case.
    static func make(_ urls: [URL], taken: Set<String>, choice: ConflictChoice) -> [UploadPlan] {
        var names = taken, replaced: Set<String> = []
        return urls.compactMap { url in
            let original = url.lastPathComponent, key = original.lowercased()
            if taken.contains(key), choice == .skip { return nil }
            // Two files with the same name in one drop must not replace each other.
            if taken.contains(key), choice == .replace, replaced.insert(key).inserted {
                return UploadPlan(url: url, name: original, replace: true)
            }
            let name = Parse.uniqueName(original) { names.contains($0.lowercased()) }
            names.insert(name.lowercased())
            return UploadPlan(url: url, name: name, replace: false)
        }
    }
}
