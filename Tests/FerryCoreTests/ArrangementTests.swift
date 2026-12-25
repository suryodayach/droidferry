import XCTest
@testable import FerryCore

final class ArrangementTests: XCTestCase {
    let calendar: Calendar = { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "UTC")!; return c }()
    lazy var now = calendar.date(from: DateComponents(year: 2026, month: 12, day: 25, hour: 9))!

    func file(_ name: String, size: Int64 = 1, daysAgo: Int = 0, dir: Bool = false) -> RemoteFile {
        RemoteFile(path: "/sdcard/" + name, isDirectory: dir, size: size, modified: calendar.date(byAdding: .day, value: -daysAgo, to: now)!)
    }
    func names(_ a: Arrangement, _ f: [RemoteFile]) -> [[String]] { a.sections(f, now: now, calendar: calendar).map { $0.files.map(\.name) } }
    func titles(_ a: Arrangement, _ f: [RemoteFile]) -> [String?] { a.sections(f, now: now, calendar: calendar).map(\.title) }

    func testSortsKeepFoldersFirstAndNumbersNatural() {
        let f = [file("b10.txt", size: 5), file("b9.txt", size: 9), file("Z", dir: true), file("A", dir: true)]
        XCTAssertEqual(names(.init(), f), [["A", "Z", "b9.txt", "b10.txt"]])
        XCTAssertEqual(names(.init(sort: .name, ascending: false), f), [["Z", "A", "b10.txt", "b9.txt"]])
        XCTAssertEqual(names(.init(sort: .size, ascending: false), f), [["A", "Z", "b9.txt", "b10.txt"]])
        XCTAssertEqual(names(.init(), []), [])
    }

    func testGroupsByDate() {
        let f = [file("old.jpg", daysAgo: 60), file("t.jpg"), file("y.jpg", daysAgo: 1), file("w.jpg", daysAgo: 5), file("m.jpg", daysAgo: 20), file("d", dir: true)]
        let newest = titles(.init(sort: .date, ascending: false, group: .date), f)
        XCTAssertEqual(Array(newest.prefix(5)), ["Folders", "Today", "Yesterday", "Previous 7 Days", "Previous 30 Days"])
        XCTAssertEqual(newest.count, 6)
        let oldest = names(.init(sort: .date, ascending: true, group: .date), f)
        XCTAssertEqual(oldest.map { $0[0] }, ["d", "old.jpg", "m.jpg", "w.jpg", "y.jpg", "t.jpg"])
    }

    func testGroupsByKindAndSize() {
        let f = [file("a.MP4", size: 200_000_000), file("b.jpg", size: 2_000_000), file("c.weird"), file("d.apk")]
        XCTAssertEqual(titles(.init(group: .kind), f), ["Images", "Videos", "Apps", "Other"])
        XCTAssertEqual(titles(.init(group: .size), f), ["100 MB to 1 GB", "1 to 10 MB", "Under 1 MB"])
    }

    func testMediaIDs() {
        let out = "Row: 0 _id=31, _data=/storage/emulated/0/DCIM/a, b.jpg\nRow: 1 _id=9, _data=/storage/emulated/0/DCIM/sub/c.jpg\nNo result found.\n"
        XCTAssertEqual(Parse.mediaIDs(out, directory: "/storage/emulated/0/DCIM"), ["a, b.jpg": 31])
    }
}
