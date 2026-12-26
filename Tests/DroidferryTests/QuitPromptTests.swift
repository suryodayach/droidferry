import XCTest
@testable import Droidferry

final class QuitPromptTests: XCTestCase {
    func testPlainQuitHasNothingToSay() {
        XCTAssertNil(QuitPrompt.detail(transfers: 0, sawDebugging: false, closingWindow: false))
    }

    func testClosingTheWindowAlwaysExplainsTheMenuBar() {
        XCTAssertEqual(QuitPrompt.detail(transfers: 0, sawDebugging: false, closingWindow: true),
                       "You can keep Droidferry running and still drop files on its menu bar icon. Its Dock icon opens the window again.")
    }

    func testWarnsAboutRunningTransfers() {
        XCTAssertEqual(QuitPrompt.detail(transfers: 1, sawDebugging: false, closingWindow: false),
                       "1 transfer is still running. Quitting stops it and removes the unfinished file.")
        XCTAssertEqual(QuitPrompt.detail(transfers: 3, sawDebugging: false, closingWindow: true),
                       "3 transfers are still running. Quitting stops them and removes the unfinished files.\n\nKeep Droidferry running to let them finish.")
    }

    func testRemindsAboutUSBDebuggingLast() {
        XCTAssertEqual(QuitPrompt.detail(transfers: 0, sawDebugging: true, closingWindow: false), QuitPrompt.reminder)
        let all = QuitPrompt.detail(transfers: 2, sawDebugging: true, closingWindow: true)
        XCTAssertEqual(all?.components(separatedBy: "\n\n").count, 3)
        XCTAssertEqual(all?.hasSuffix(QuitPrompt.reminder), true)
    }
}
