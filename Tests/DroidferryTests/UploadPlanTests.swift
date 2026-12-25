import XCTest
@testable import Droidferry
import FerryCore

final class UploadPlanTests: XCTestCase {
    @MainActor func testRunningUploadsAreNotTreatedAsLeftovers() {
        let name = "droidferry-test-" + UUID().uuidString, log = PartialLog(defaults: UserDefaults(suiteName: name)!)
        defer { UserDefaults.standard.removePersistentDomain(forName: name) }
        let u = UnfinishedUpload(partial: "/a.part", final: "/a")
        log.begin(u, "S"); XCTAssertEqual(log.unfinished("S"), [])
        log.end(u, "S", complete: false); XCTAssertEqual(log.unfinished("S"), [u])
        log.begin(u, "S"); log.end(u, "S", complete: true); XCTAssertEqual(log.unfinished("S"), [])
    }

    func plan(_ names: [String], _ choice: ConflictChoice) -> [String] {
        UploadPlan.make(names.map { URL(fileURLWithPath: "/x/" + $0) }, taken: ["a.jpg"], choice: choice).map { $0.name + ($0.replace ? " (replace)" : "") }
    }
    func testConflicts() {
        XCTAssertEqual(plan(["A.jpg", "b.jpg"], .keepBoth), ["A 2.jpg", "b.jpg"])
        XCTAssertEqual(plan(["A.jpg", "b.jpg"], .skip), ["b.jpg"])
        XCTAssertEqual(plan(["A.jpg", "b.jpg"], .replace), ["A.jpg (replace)", "b.jpg"])
    }
    func testSameNameTwiceInOneDropNeverOverwrites() {
        XCTAssertEqual(plan(["b.jpg", "b.jpg"], .replace), ["b.jpg", "b 2.jpg"])
        XCTAssertEqual(plan(["a.jpg", "a.jpg"], .replace), ["a.jpg (replace)", "a 2.jpg"])
    }
}
