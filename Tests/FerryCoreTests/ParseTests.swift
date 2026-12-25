import XCTest
@testable import FerryCore

final class ParseTests: XCTestCase {
    func testDevices() {
        let d = Parse.devices("""
        * daemon started successfully
        List of devices attached
        emulator-5554          device product:x model:Pixel_9 device:y transport_id:2
        ABC123\tunauthorized usb:1-1
        XYZ offline
        """)
        XCTAssertEqual(d.map(\.serial), ["emulator-5554", "ABC123", "XYZ"])
        XCTAssertEqual(d.map(\.state), [.ready, .unauthorized, .offline])
        XCTAssertEqual(d[0].name, "Pixel 9")
    }

    func testListingKeepsSpacesInNames() {
        let f = Parse.stat("81b0 12 1700000000 /sdcard/a  b.txt\n41f8 3452 1700000000 /sdcard//DCIM\nbad\n")
        XCTAssertEqual(f.map(\.path), ["/sdcard/a  b.txt", "/sdcard/DCIM"])
        XCTAssertEqual(f.map(\.isDirectory), [false, true])
        XCTAssertEqual(f[0].size, 12)
    }

    func testQuote() { XCTAssertEqual(Parse.quote("it's $HOME"), "'it'\\''s $HOME'") }

    /// Feeds hostile names through a real shell, which must hand them back unchanged.
    func testQuoteSurvivesARealShell() throws {
        for name in ["x'\u{301};echo hacked;'\u{301}.jpg", "'", "a\r\n'\u{200D}b", "$(id)`id`\\", "it's"] {
            let p = Process(), out = Pipe()
            p.executableURL = URL(fileURLWithPath: "/bin/sh"); p.arguments = ["-c", "printf %s " + Parse.quote(name)]; p.standardOutput = out
            try p.run()
            let back = out.fileHandleForReading.readDataToEndOfFile()
            XCTAssertEqual(back, Data(name.utf8), name)
        }
    }

    func testNamesAreCheckedByScalar() {
        for bad in ["a/\u{301}b", "a\r\nb", "a\n\u{301}"] { XCTAssertFalse(Parse.isValidName(bad)) }
    }

    func testListingHandlesCarriageReturnsAndCutOffOutput() {
        let good = "81b0 1 1 /d/Icon\r\n81b0 2 1 /d/b\nEND 0\n"
        XCTAssertEqual(Parse.listing(good)?.files.map(\.name), ["Icon\r", "b"])
        XCTAssertNil(Parse.listing("81b0 1 1 /d/a\n81b0 2 1 /d/hal"))
    }

    func testWirelessSerialWithSpace() {
        let d = Parse.devices("adb-X (2)._adb-tls-connect._tcp\tdevice product:p model:Pixel_9 transport_id:4")
        XCTAssertEqual(d.map(\.serial), ["adb-X (2)._adb-tls-connect._tcp"]); XCTAssertEqual(d.first?.state, .ready); XCTAssertEqual(d.first?.name, "Pixel 9")
    }

    func testProgress() {
        XCTAssertEqual(Parse.progress("\r[  4%] /a\r[ 42%] /a: 10%"), 0.42)
        XCTAssertNil(Parse.progress("[  ?] /a"))
    }

    func testPackageNames() {
        XCTAssertTrue(Parse.isPackageName("com.example.my_app2"))
        for bad in ["", "app", "com.a;rm", "com.a b", "com..a", "$(x).y"] { XCTAssertFalse(Parse.isPackageName(bad), bad) }
    }

    func testUniqueName() {
        let taken: Set = ["a.jpg", "a 2.jpg", "dir"]
        XCTAssertEqual(Parse.uniqueName("a.jpg", taken: taken.contains), "a 3.jpg")
        XCTAssertEqual(Parse.uniqueName("dir", taken: taken.contains), "dir 2")
        XCTAssertEqual(Parse.uniqueName("b", taken: taken.contains), "b")
    }
}
