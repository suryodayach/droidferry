import Foundation

/// Fetches Google's own platform-tools package. Google's SDK terms restrict
/// redistribution, so adb is downloaded by the user instead of shipped here.
public enum PlatformTools {
    public static let termsURL = URL(string: "https://developer.android.com/studio/terms")!
    static let packageURL = URL(string: "https://dl.google.com/android/repository/platform-tools-latest-darwin.zip")!
    static let googleTeam = "EQHXZ8M8AV"

    static var folder: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Droidferry/platform-tools")
    }
    public static var installedADB: URL { folder.appendingPathComponent("adb") }

    public static func install() async throws { try await install(to: folder) }

    static func install(to folder: URL) async throws {
        let fm = FileManager.default
        let (zip, response) = try await URLSession.shared.download(from: packageURL)
        defer { try? fm.removeItem(at: zip) }
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw ADBError.failed("Google's download server did not respond as expected.") }
        let work = fm.temporaryDirectory.appendingPathComponent("droidferry-" + UUID().uuidString)
        try fm.createDirectory(at: work, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: work) }
        let unzip = try await ProcessRunner.run(URL(fileURLWithPath: "/usr/bin/ditto"), ["-xk", zip.path, work.path], timeout: 120)
        let tools = work.appendingPathComponent("platform-tools")
        guard unzip.status == 0 else { throw ADBError.failed("The download could not be unpacked.") }
        try await verify(tools.appendingPathComponent("adb"))
        try fm.createDirectory(at: folder.deletingLastPathComponent(), withIntermediateDirectories: true)
        if fm.fileExists(atPath: folder.path) { try fm.removeItem(at: folder) }
        try fm.moveItem(at: tools, to: folder)
    }

    /// Refuses anything that is not signed by Google.
    static func verify(_ adb: URL) async throws {
        let rule = "=anchor apple generic and certificate leaf[subject.OU] = \"\(googleTeam)\""
        let r = try await ProcessRunner.run(URL(fileURLWithPath: "/usr/bin/codesign"), ["--verify", "--strict", "-R", rule, adb.path], timeout: 60)
        guard r.status == 0 else { throw ADBError.failed("The downloaded adb is not signed by Google, so it was not installed.") }
    }
}
