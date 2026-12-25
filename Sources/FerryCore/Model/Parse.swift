import Foundation

public enum Parse {
    public static func isPackageName(_ s: String) -> Bool {
        s.wholeMatch(of: #/[A-Za-z][A-Za-z0-9_]*(\.[A-Za-z0-9_]+)+/#) != nil
    }

    // Swift compares whole characters, and an apostrophe, slash or line break can be
    // part of a longer one ("'" plus an accent, or "\r\n"). The phone sees bytes, so
    // everything below that matters for safety works on scalars or bytes instead.

    /// Quotes a string for the phone's shell. Single quotes stop all expansion.
    public static func quote(_ s: String) -> String {
        var out = String.UnicodeScalarView()
        out.append("'")
        for c in s.unicodeScalars { if c == "'" { out.append(contentsOf: "'\\''".unicodeScalars) } else { out.append(c) } }
        out.append("'")
        return String(out)
    }

    static func lines(_ s: String) -> [String] { s.utf8.split(separator: 10).map { String(decoding: $0, as: UTF8.self) } }

    public static func join(_ dir: String, _ name: String) -> String {
        dir.hasSuffix("/") ? dir + name : dir + "/" + name
    }

    public static func isValidName(_ n: String) -> Bool {
        !n.isEmpty && n != "." && n != ".." && !n.unicodeScalars.contains { $0 == "/" || $0 == "\0" || $0 == "\n" }
    }

    public static func devices(_ output: String) -> [Device] {
        output.split(whereSeparator: \.isNewline).compactMap { line in
            if line.hasPrefix("List of devices") || line.hasPrefix("*") { return nil }
            var f = line.split(whereSeparator: { $0 == " " || $0 == "\t" }).map(String.init)
            // Wireless serials can contain a space, as in "adb-X (2)._adb-tls-connect._tcp".
            if let m = line.firstMatch(of: #/^(.+?)[ \t]+(device|offline|unauthorized)(?:[ \t]|$)/#) {
                f = [String(m.1), String(m.2)] + f.filter { $0.hasPrefix("model:") }
            }
            guard f.count >= 2 else { return nil }
            let state: Device.State = switch f[1] {
            case "device": .ready
            case "unauthorized": .unauthorized
            case "offline": .offline
            default: .other(f[1])
            }
            let model = f.first { $0.hasPrefix("model:") }.map { String($0.dropFirst(6)) }
            return Device(serial: f[0], state: state, model: model)
        }
    }

    /// Parses lines of `stat -c '%f %s %Y %n'` (hex mode, size, mtime, path).
    public static func stat(_ output: String) -> [RemoteFile] {
        lines(output).compactMap { line in
            let f = line.split(separator: " ", maxSplits: 3, omittingEmptySubsequences: false)
            guard f.count == 4, let mode = UInt32(f[0], radix: 16),
                  let size = Int64(f[1]), let time = TimeInterval(f[2]), f[3].hasPrefix("/") else { return nil }
            let path = String(f[3]).replacing(#/\/{2,}/#, with: "/")
            guard isValidName((path as NSString).lastPathComponent) else { return nil }
            return RemoteFile(path: path, isDirectory: mode & 0xF000 == 0x4000,
                              size: size, modified: Date(timeIntervalSince1970: time))
        }
    }

    static let endMarker = "END "

    /// Parses a listing that finishes with `END <exit code>`. Without that line the
    /// phone went away part-way, and a partial list must not pass for the whole folder.
    static func listing(_ output: String) -> (files: [RemoteFile], status: Int)? {
        guard let last = lines(output).last, last.hasPrefix(endMarker), let status = Int(last.dropFirst(endMarker.count)) else { return nil }
        return (stat(output), status)
    }

    /// Parses `content query` rows such as `Row: 0 _id=31, _data=/storage/emulated/0/DCIM/a.jpg`.
    public static func mediaIDs(_ output: String, directory: String) -> [String: Int] {
        var ids: [String: Int] = [:]
        for line in lines(output) {
            guard let m = line.wholeMatch(of: #/Row: \d+ _id=(\d+), _data=(.+)/#), let id = Int(m.1) else { continue }
            let path = String(m.2) as NSString
            if path.deletingLastPathComponent == directory { ids[path.lastPathComponent] = id }
        }
        return ids
    }

    /// The last overall percentage in a chunk of adb output, such as `[ 42%] /sdcard/a`.
    public static func progress(_ chunk: String) -> Double? {
        guard let m = chunk.matches(of: #/\[\s*(\d{1,3})%\]/#).last, let v = Double(m.1) else { return nil }
        return min(v, 100) / 100
    }

    public static func uniqueName(_ name: String, taken: (String) -> Bool) -> String {
        guard taken(name) else { return name }
        let ns = name as NSString
        let ext = ns.pathExtension, base = ns.deletingPathExtension
        var i = 2
        while true {
            let candidate = ext.isEmpty ? "\(name) \(i)" : "\(base) \(i).\(ext)"
            if !taken(candidate) { return candidate }
            i += 1
        }
    }
}
