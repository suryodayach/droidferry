import Foundation

extension ADB {
    /// A name with a line break would be read as a different file, so leave those out.
    static let skipLineBreaks = "! -name '*\n*'"

    public func list(_ serial: String, _ dir: String, scope: Scope = .shared) async throws -> [RemoteFile] {
        // The trailing slash follows /sdcard, which is a symlink.
        let root = Parse.quote(dir.hasSuffix("/") ? dir : dir + "/")
        let r = try await shell(serial, scope, "find \(root) -mindepth 1 -maxdepth 1 \(Self.skipLineBreaks) -exec stat -L -c '%f %s %Y %n' {} +; echo \"\(Parse.endMarker)$?\"")
        guard let (files, status) = Parse.listing(r.stdout) else { throw r.status == 0 ? .failed("The phone stopped responding.") : Self.error(r) }
        // Unreadable children make find fail while the rest is still good.
        if files.isEmpty && status != 0 { throw Self.error(r) }
        return files.filter { !$0.name.hasPrefix(Self.tempPrefix) }
    }

    public func makeDirectory(_ serial: String, in dir: String, name: String, scope: Scope = .shared) async throws {
        guard Parse.isValidName(name) else { throw ADBError.invalidName(name) }
        let path = Parse.quote(Parse.join(dir, name))
        try await commit(serial, scope, "[ -e \(path) ] && exit 17; mkdir \(path)", name: name)
    }

    public func delete(_ serial: String, _ files: [RemoteFile], scope: Scope = .shared) async throws {
        for f in files {
            guard f.path.hasPrefix("/"), Parse.isValidName(f.name) else { throw ADBError.invalidName(f.name) }
            try await commit(serial, scope, "rm -rf \(Parse.quote(f.path))", name: f.name)
        }
    }

    public func rename(_ serial: String, _ file: RemoteFile, to name: String, scope: Scope = .shared) async throws {
        guard Parse.isValidName(name) else { throw ADBError.invalidName(name) }
        guard name != file.name else { return }
        let dir = (file.path as NSString).deletingLastPathComponent
        let from = Parse.quote(file.path), to = Parse.quote(Parse.join(dir, name))
        if scope == .shared, name.lowercased() == file.name.lowercased() {
            // Shared storage ignores case, so a case-only rename goes through a temporary name.
            let tmp = Parse.quote(Parse.join(dir, Self.tempPrefix + UUID().uuidString))
            try await commit(serial, scope, "mv \(from) \(tmp) && if [ -e \(to) ]; then mv \(tmp) \(from); exit 17; fi && { mv \(tmp) \(to) || { mv \(tmp) \(from); exit 1; }; }", name: name)
            return
        }
        try await commit(serial, scope, "[ -e \(to) ] && exit 17; mv \(from) \(to)", name: name)
    }
}
