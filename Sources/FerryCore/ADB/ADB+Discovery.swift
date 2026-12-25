import Foundation

extension ADB {
    /// Returns the given folders that exist, in the same order.
    public func existing(_ serial: String, _ dirs: [String]) async throws -> [String] {
        let list = dirs.map(Parse.quote).joined(separator: " ")
        let out = try await check(serial, "for d in \(list); do [ -d \"$d\" ] && echo \"$d\"; done; true")
        return out.split(separator: "\n").map(String.init)
    }

    /// SD cards and USB drives, such as /storage/1A2B-3C4D.
    public func removableVolumes(_ serial: String) async throws -> [String] {
        let out = try await check(serial, "ls /storage")
        return out.split(whereSeparator: \.isWhitespace).map(String.init)
            .filter { $0.wholeMatch(of: #/[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}/#) != nil }.map { "/storage/" + $0 }
    }

    public func debuggableApps(_ serial: String) async throws -> [String] {
        let out = try await check(serial, """
        for p in $(pm list packages -3 | cut -d: -f2); do run-as $p true >/dev/null 2>&1 </dev/null && echo $p; done; true
        """, timeout: 90)
        return out.split(whereSeparator: \.isWhitespace).map(String.init).filter(Parse.isPackageName).sorted()
    }

    /// The newest camera, screenshot, recording and download files from the last 30 days.
    public func recentFiles(_ serial: String, limit: Int = 12) async throws -> [RemoteFile] {
        let out = try await check(serial, """
        for d in /sdcard/DCIM /sdcard/Pictures /sdcard/Movies /sdcard/Download /sdcard/Recordings; do \
        [ -d $d ] && find $d -type f -mtime -30 \(Self.skipLineBreaks) -not -path '*/.*' -exec stat -c '%Y|%f %s %Y %n' {} + 2>/dev/null; \
        done | sort -rn | head -n \(limit) | cut -d'|' -f2-
        """, timeout: 60)
        return Parse.stat(out)
    }

    public func install(_ serial: String, apk: URL) async throws {
        let r = try await ProcessRunner.run(executable, ["-s", serial, "install", "-r", apk.path], timeout: 600)
        guard r.status == 0 else { throw Self.error(r) }
    }
}
