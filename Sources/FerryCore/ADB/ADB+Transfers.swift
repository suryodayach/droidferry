import Foundation

extension ADB {
    /// Copies to a temporary name and renames at the end, so a cancelled or
    /// failed transfer never leaves a half-written file under the real name.
    public func push(_ serial: String, local: URL, toDirectory dir: String, name: String, replace: Bool,
                     scope: Scope = .shared, id token: UUID = UUID(), progress: @escaping @Sendable (Double) -> Void) async throws {
        guard Parse.isValidName(name) else { throw ADBError.invalidName(name) }
        let id = Self.tempPrefix + token.uuidString
        let tmpPath = Parse.join(dir, id + ".part")
        let tmp = Parse.quote(tmpPath), final = Parse.quote(Parse.join(dir, name))
        let backup = Parse.quote(Parse.join(dir, id + ".old"))
        // adb cannot write into private storage, so those files go through a relay
        // folder that the app can read.
        let landing = scope == .shared ? tmpPath : "/data/local/tmp/" + id
        do {
            try await transfer(["-s", serial, "push", local.path, landing], progress)
            try await restoreEmptyFolders(serial, local: local, remote: landing)
            if scope != .shared {
                try await check(serial, "chmod -R a+rX \(Parse.quote(landing))")
                try await commit(serial, scope, "cp -R \(Parse.quote(landing)) \(tmp) && chmod -R u+rwX,go-rwx \(tmp)", name: name)
            }
            let script = replace
                ? """
                if [ -f \(final) ] && [ -f \(tmp) ]; then mv -f \(tmp) \(final); exit $?; fi
                if [ -e \(final) ]; then mv \(final) \(backup) || exit 1; fi
                if mv \(tmp) \(final); then rm -rf \(backup); else [ -e \(backup) ] && mv \(backup) \(final); exit 1; fi
                """
                : "[ -e \(final) ] && exit 17; mv \(tmp) \(final)"
            // Detached: cancelling here must not interrupt the swap halfway.
            try await Task.detached { try await commit(serial, scope, script, name: name) }.value
        } catch {
            await cleanUp(serial, scope, tmp: tmp, landing: landing)
            throw error
        }
        if scope != .shared { await cleanUp(serial, .shared, tmp: Parse.quote(landing), landing: landing) }
    }

    /// Where an upload with this id is written until it is complete.
    public static func partialPath(in dir: String, id: UUID) -> String { Parse.join(dir, tempPrefix + id.uuidString + ".part") }

    /// Tidies up after uploads that were cut off by an unplugged phone or a crash.
    /// If that happened while swapping a folder, the original is put back.
    public func recover(_ serial: String, _ uploads: [UnfinishedUpload]) async throws {
        for u in uploads where (u.partial as NSString).lastPathComponent.wholeMatch(of: #/\.droidferry-[0-9A-F-]{36}\.part/#) != nil {
            let part = Parse.quote(u.partial), final = Parse.quote(u.final)
            let old = Parse.quote(String(u.partial.dropLast(".part".count)) + ".old")
            try await check(serial, "if [ -e \(old) ]; then if [ -e \(final) ]; then rm -rf \(old); else mv \(old) \(final) || exit 1; fi; fi; rm -rf \(part)", timeout: 120)
        }
    }

    private func cleanUp(_ serial: String, _ scope: Scope, tmp: String, landing: String) async {
        await Task.detached {
            _ = try? await shell(serial, scope, "rm -rf \(tmp)")
            if scope != .shared { _ = try? await shell(serial, "rm -rf \(Parse.quote(landing))") }
        }.value
    }

    public func pull(_ serial: String, remote: String, to destination: URL, replace: Bool, scope: Scope = .shared,
                     size: Int64 = 0, progress: @escaping @Sendable (Double) -> Void) async throws {
        let fm = FileManager.default
        let staging = destination.deletingLastPathComponent()
            .appendingPathComponent(Self.tempPrefix + UUID().uuidString + ".part")
        try fm.createDirectory(at: staging, withIntermediateDirectories: false)
        defer { try? fm.removeItem(at: staging) }
        let item: URL
        if scope == .shared {
            item = staging.appendingPathComponent("item")
            try await transfer(["-s", serial, "pull", "-a", remote, item.path], progress)
            // adb pull leaves out empty folders.
            let dirs = try await check(serial, "[ -d \(Parse.quote(remote)) ] && cd \(Parse.quote(remote)) && find . -type d; true", timeout: 120)
            for d in Parse.lines(dirs) where !d.split(separator: "/").contains("..") {
                try fm.createDirectory(at: item.appendingPathComponent(String(d)), withIntermediateDirectories: true)
            }
        } else {
            item = try await pullPrivate(serial, remote: remote, scope: scope, staging: staging, size: size, progress: progress)
        }
        try Task.checkCancellation()
        if fm.fileExists(atPath: destination.path) {
            guard replace else { throw ADBError.alreadyExists(destination.lastPathComponent) }
            _ = try fm.replaceItemAt(destination, withItemAt: item)
        } else {
            try fm.moveItem(at: item, to: destination)
        }
    }

    private func pullPrivate(_ serial: String, remote: String, scope: Scope, staging: URL, size: Int64,
                             progress: @escaping @Sendable (Double) -> Void) async throws -> URL {
        let path = remote as NSString
        guard Parse.isValidName(path.lastPathComponent) else { throw ADBError.invalidName(path.lastPathComponent) }
        let archive = staging.appendingPathComponent("archive.tar"), out = staging.appendingPathComponent("out")
        try FileManager.default.createDirectory(at: out, withIntermediateDirectories: false)
        FileManager.default.createFile(atPath: archive.path, contents: nil)
        let handle = try FileHandle(forWritingTo: archive)
        defer { try? handle.close() }
        let script = "cd \(Parse.quote(path.deletingLastPathComponent)) && tar -cf - \(Parse.quote("./" + path.lastPathComponent))"
        let counter = ByteCounter()
        let r = try await ProcessRunner.run(executable, ["-s", serial, "shell", "-T", Self.wrap(scope, script)], timeout: nil) { data in
            try handle.write(contentsOf: data)
            let done = counter.add(data.count)
            if size > 0 { progress(min(Double(done) / Double(size), 1)) }
        }
        guard r.status == 0 else { throw Self.error(r) }
        let x = try await ProcessRunner.run(URL(fileURLWithPath: "/usr/bin/tar"), ["-xf", archive.path, "-C", out.path], timeout: nil)
        guard x.status == 0 else { throw Self.error(x) }
        return out.appendingPathComponent(path.lastPathComponent)
    }

    /// adb push leaves out empty folders.
    private func restoreEmptyFolders(_ serial: String, local: URL, remote: String) async throws {
        let fm = FileManager.default
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: local.path, isDirectory: &isDir), isDir.boolValue else { return }
        var empty: [String] = []
        if try fm.contentsOfDirectory(atPath: local.path).isEmpty { empty.append(remote) }
        let paths = fm.enumerator(atPath: local.path)
        while let sub = paths?.nextObject() as? String {
            guard paths?.fileAttributes?[.type] as? FileAttributeType == .typeDirectory,
                  (try? fm.contentsOfDirectory(atPath: local.appendingPathComponent(sub).path).isEmpty) == true else { continue }
            empty.append(Parse.join(remote, sub))
        }
        for start in stride(from: 0, to: empty.count, by: 100) {
            let batch = empty[start..<min(start + 100, empty.count)].map(Parse.quote).joined(separator: " ")
            try await check(serial, "mkdir -p \(batch)")
        }
    }

    private func transfer(_ args: [String], _ progress: @escaping @Sendable (Double) -> Void) async throws {
        let r = try await ProcessRunner.runInTerminal(executable, args) { chunk in
            if let p = Parse.progress(chunk) { progress(p) }
        }
        guard r.status == 0 else { throw Self.error(r) }
    }
}

private final class ByteCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var total = 0
    func add(_ n: Int) -> Int { lock.withLock { total += n; return total } }
}

public struct UnfinishedUpload: Codable, Hashable, Sendable {
    public let partial: String
    public let final: String
    public init(partial: String, final: String) { self.partial = partial; self.final = final }
}
