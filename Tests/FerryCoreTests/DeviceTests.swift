import ImageIO
import XCTest
@testable import FerryCore

/// Runs against a real device or emulator. Opt in with DROIDFERRY_TEST_SERIAL.
/// Everything happens inside one new folder on the phone, removed afterwards.
final class DeviceTests: XCTestCase {
    var adb: ADB!, serial = "", remote = "", local: URL!

    override func setUp() async throws {
        guard let s = ProcessInfo.processInfo.environment["DROIDFERRY_TEST_SERIAL"] else {
            throw XCTSkip("DROIDFERRY_TEST_SERIAL is not set")
        }
        serial = s
        adb = try XCTUnwrap(ADB.locate())
        let name = "droidferry-test-" + UUID().uuidString
        remote = "/sdcard/" + name
        try await adb.makeDirectory(serial, in: "/sdcard", name: name)
        local = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        try FileManager.default.createDirectory(at: local, withIntermediateDirectories: true)
    }

    override func tearDown() async throws {
        guard !remote.isEmpty else { return }
        _ = try await adb.shell(serial, "rm -rf \(Parse.quote(remote))")
        try? FileManager.default.removeItem(at: local)
    }

    func write(_ name: String, _ data: Data) throws -> URL {
        let u = local.appendingPathComponent(name); try data.write(to: u); return u
    }

    func testAwkwardNamesRoundTrip() async throws {
        for name in ["plain.txt", "two  spaces.txt", "it's $HOME `x`.txt", "नमस्ते 🎉.txt", "-rf.txt", "a&b;(c) [d].txt", "x'\u{301};touch hacked;'\u{301}.txt"] {
            let data = Data(name.utf8)
            let src = try write(name, data)
            try await adb.push(serial, local: src, toDirectory: remote, name: name, replace: false) { _ in }
            let back = local.appendingPathComponent("back")
            try await adb.pull(serial, remote: Parse.join(remote, name), to: back, replace: true) { _ in }
            XCTAssertEqual(try Data(contentsOf: back), data, name)
            let listed = try await adb.list(serial, remote)
            XCTAssertTrue(listed.contains { $0.name == name && $0.size == data.count }, name)
        }
    }

    /// A line break must not make one file look like another.
    func testLineBreakInNameIsLeftOut() async throws {
        let dir = "/data/local/tmp/" + (remote as NSString).lastPathComponent
        _ = try await adb.shell(serial, "mkdir \(dir) && cd \(dir) && touch a \"$(printf 'a\\nb')\" \"$(printf 'Icon\\r')\"")
        let files = try await adb.list(serial, dir)
        _ = try await adb.shell(serial, "rm -rf \(dir)")
        XCTAssertEqual(files.map(\.name).sorted(), ["Icon\r", "a"])
    }

    func testFolderRoundTrip() async throws {
        let dir = local.appendingPathComponent("tree/sub dir/empty")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        _ = try write("tree/sub dir/f.txt", Data("hi".utf8))
        try await adb.push(serial, local: local.appendingPathComponent("tree"), toDirectory: remote, name: "tree", replace: false) { _ in }
        let back = local.appendingPathComponent("back")
        try await adb.pull(serial, remote: remote + "/tree", to: back, replace: false) { _ in }
        XCTAssertEqual(try String(contentsOf: back.appendingPathComponent("sub dir/f.txt"), encoding: .utf8), "hi")
        XCTAssertTrue(FileManager.default.fileExists(atPath: back.appendingPathComponent("sub dir/empty").path))
    }

    func testEmptyFolderAndRecentFiles() async throws {
        let dir = local.appendingPathComponent("nothing")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try await adb.push(serial, local: dir, toDirectory: remote, name: "nothing", replace: false) { _ in }
        let listed = try await adb.list(serial, remote)
        XCTAssertEqual(listed.map(\.isDirectory), [true])

        let name = "droidferry-test-\(UUID().uuidString).txt"
        let src = try write(name, Data("x".utf8))
        try await adb.push(serial, local: src, toDirectory: "/sdcard/Download", name: name, replace: false) { _ in }
        let recent = try await adb.recentFiles(serial)
        _ = try await adb.shell(serial, "rm -f /sdcard/Download/\(name)")
        XCTAssertTrue(recent.contains { $0.name == name }, "\(recent.map(\.path))")
    }

    /// Needs a debuggable app: works in one new folder inside its cache.
    func testPrivateStorage() async throws {
        let apps = try await adb.debuggableApps(serial)
        guard let package = apps.first else { throw XCTSkip("no debuggable app installed") }
        let scope = Scope.app(package), cache = "/data/data/\(package)/cache", name = "droidferry-test-" + UUID().uuidString
        try await adb.makeDirectory(serial, in: cache, name: name, scope: scope)
        let dir = cache + "/" + name
        do {
            try FileManager.default.createDirectory(at: local.appendingPathComponent("t/empty"), withIntermediateDirectories: true)
            _ = try write("t/it's a.db", Data([0, 13, 10, 255, 4]))
            try await adb.push(serial, local: local.appendingPathComponent("t"), toDirectory: dir, name: "t", replace: false, scope: scope) { _ in }
            try await adb.push(serial, local: local.appendingPathComponent("t"), toDirectory: dir, name: "t", replace: true, scope: scope) { _ in }
            let back = local.appendingPathComponent("back")
            try await adb.pull(serial, remote: dir + "/t", to: back, replace: false, scope: scope) { _ in }
            XCTAssertEqual(try Data(contentsOf: back.appendingPathComponent("it's a.db")), Data([0, 13, 10, 255, 4]))
            XCTAssertTrue(FileManager.default.fileExists(atPath: back.appendingPathComponent("empty").path))
            let left = try await adb.shell(serial, scope, "ls -A \(dir)")
            XCTAssertEqual(left.stdout, "t\n")
            let relay = try await adb.shell(serial, "ls -A /data/local/tmp")
            XCTAssertFalse(relay.stdout.contains(ADB.tempPrefix))
        } catch { XCTFail("\(error)") }
        _ = try await adb.shell(serial, scope, "rm -rf \(dir)")
    }

    /// A small picture, a large one Android must shrink, and a screen recording.
    func testThumbnails() async throws {
        let small = try write("small.png", Self.picture(300, 200, type: "public.png"))
        let large = try write("large.jpg", Self.picture(3000, 2400, type: "public.jpeg"))
        for f in [small, large] {
            try await adb.push(serial, local: f, toDirectory: remote, name: f.lastPathComponent, replace: false) { _ in }
        }
        _ = try await adb.shell(serial, "screenrecord --time-limit 1 \(remote)/clip.mp4")
        let clip = try await adb.check(serial, "stat -c %s \(remote)/clip.mp4")
        try XCTSkipIf(clip == "0\n", "the device was too busy to record a video")
        _ = try await adb.shell(serial, "content call --method scan_volume --uri content://media --arg external_primary")
        let ids = try await adb.mediaIDs(serial, directory: remote)
        XCTAssertEqual(Set(ids.keys), ["small.png", "large.jpg", "clip.mp4"])
        for f in try await adb.list(serial, remote) {
            let t = try await adb.thumbnail(serial, f, maxPixel: 256) { ids[f.name] }
            let image = try XCTUnwrap(t?.image, f.name)
            XCTAssertLessThanOrEqual(max(image.width, image.height), 256, f.name)
        }
        let listed = try await adb.list(serial, remote)
        let big = try XCTUnwrap(listed.first { $0.name == "large.jpg" })
        XCTAssertGreaterThan(big.size, 3_000_000, "too small to test the media library route")
    }

    static func picture(_ w: Int, _ h: Int, type: String) -> Data {
        var pixels = Data(count: w * h * 4)
        pixels.withUnsafeMutableBytes { arc4random_buf($0.baseAddress!, $0.count) }
        let image = CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: w * 4, space: CGColorSpaceCreateDeviceRGB(),
                            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue), provider: CGDataProvider(data: pixels as CFData)!,
                            decode: nil, shouldInterpolate: false, intent: .defaultIntent)!
        let out = NSMutableData()
        let d = CGImageDestinationCreateWithData(out, type as CFString, 1, nil)!
        CGImageDestinationAddImage(d, image, nil)
        CGImageDestinationFinalize(d)
        return out as Data
    }

    func testReplaceAndConflict() async throws {
        let a = try write("a", Data("old".utf8)), b = try write("b", Data("new".utf8))
        try await adb.push(serial, local: a, toDirectory: remote, name: "x", replace: false) { _ in }
        do {
            try await adb.push(serial, local: b, toDirectory: remote, name: "x", replace: false) { _ in }
            XCTFail("expected a conflict")
        } catch { XCTAssertEqual(error as? ADBError, .alreadyExists("x")) }
        var text = try await adb.check(serial, "cat \(remote)/x")
        XCTAssertEqual(text, "old")
        try await adb.push(serial, local: b, toDirectory: remote, name: "x", replace: true) { _ in }
        text = try await adb.check(serial, "cat \(remote)/x")
        XCTAssertEqual(text, "new")
        let names = try await adb.check(serial, "ls -A \(remote)")
        XCTAssertEqual(names, "x\n", "temporary files were left behind")
    }

    func testRenameAndDelete() async throws {
        try await adb.makeDirectory(serial, in: remote, name: "One")
        var f = try await adb.list(serial, remote)
        try await adb.rename(serial, f[0], to: "one")
        f = try await adb.list(serial, remote)
        XCTAssertEqual(f.map(\.name), ["one"])
        try await adb.delete(serial, f)
        f = try await adb.list(serial, remote)
        XCTAssertTrue(f.isEmpty)
    }

    final class Seen: @unchecked Sendable {
        let lock = NSLock(); var values: [Double] = []
        func add(_ v: Double) { lock.withLock { values.append(v) } }
    }

    func testProgressAndCancelLeaveNothingBehind() async throws {
        let big = local.appendingPathComponent("big.bin")
        FileManager.default.createFile(atPath: big.path, contents: nil)
        let h = try FileHandle(forWritingTo: big)
        var block = Data(count: 1 << 20)
        for _ in 0..<120 {
            block.withUnsafeMutableBytes { arc4random_buf($0.baseAddress!, $0.count) }
            h.write(block)
        }
        try h.close()

        let seen = Seen()
        try await adb.push(serial, local: big, toDirectory: remote, name: "big", replace: false) { seen.add($0) }
        XCTAssertTrue(seen.values.contains { $0 > 0 && $0 < 1 }, "no intermediate progress: \(seen.values.prefix(5))")

        let (adb, serial, remote) = (self.adb!, self.serial, self.remote)
        let started = expectation(description: "started"); started.assertForOverFulfill = false
        let t = Task { try await adb.push(serial, local: big, toDirectory: remote, name: "big2", replace: false) { _ in started.fulfill() } }
        await fulfillment(of: [started], timeout: 20)
        t.cancel()
        do { try await t.value; XCTFail("was not cancelled") } catch { XCTAssertTrue(error is CancellationError, "\(error)") }
        let names = try await adb.check(serial, "ls -A \(remote)")
        XCTAssertEqual(names, "big\n")
    }

    func testListingMissingFolderFails() async throws {
        do { _ = try await adb.list(serial, remote + "/nope"); XCTFail("expected an error") } catch {}
    }
}
