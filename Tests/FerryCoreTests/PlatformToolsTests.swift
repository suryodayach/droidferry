import XCTest
@testable import FerryCore

final class PlatformToolsTests: XCTestCase {
    func testRejectsBinaryNotSignedByGoogle() async {
        do { try await PlatformTools.verify(URL(fileURLWithPath: "/bin/ls")); XCTFail("accepted") } catch {}
    }

    /// Downloads about 17 MB. Opt in with DROIDFERRY_TEST_DOWNLOAD=1.
    func testDownload() async throws {
        guard ProcessInfo.processInfo.environment["DROIDFERRY_TEST_DOWNLOAD"] != nil else { throw XCTSkip("opt-in") }
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        try await PlatformTools.install(to: dir.appendingPathComponent("platform-tools"))
        let r = try await ProcessRunner.run(dir.appendingPathComponent("platform-tools/adb"), ["version"], timeout: 20)
        XCTAssertTrue(r.stdout.contains("Android Debug Bridge"))
    }
}
