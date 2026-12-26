@testable import FerryCore
import SwiftUI
import XCTest
@testable import Droidferry

@MainActor
final class UnlistedPhoneTests: XCTestCase {
    private func phone(_ serial: String, debugging: Bool) throws -> USBPhone {
        try XCTUnwrap(USBPhone(vendor: 0x22b8, product: "motorola edge 60 pro", serial: serial,
                               interfaces: [debugging ? .init(cls: 255, sub: 66, proto: 1) : .init(cls: 6, sub: 1, proto: 1)]))
    }

    func testPhoneNeedingSetupComesFirstAndClears() throws {
        let store = DeviceStore(), on = try phone("A", debugging: true), off = try phone("B", debugging: false)
        store.note([on, off]); XCTAssertEqual(store.unlisted, off)
        store.note([on]); XCTAssertEqual(store.unlisted, on)
        store.note([]); XCTAssertNil(store.unlisted)
    }

    /// An emulator that is already open must not hide a phone being set up.
    func testPhoneIsNotHiddenByAnEmulator() throws {
        let store = DeviceStore(), emulator = Device(serial: "emulator-5554", state: .ready, model: nil)
        store.locateADB()
        try XCTSkipIf(store.adb == nil, "needs adb")
        store.apply([emulator], [try phone("B", debugging: false)])
        XCTAssertEqual(store.selected, "emulator-5554")
        XCTAssertEqual(store.notice, "motorola edge 60 pro is plugged in, but USB debugging is off.")
        store.isSettingUp = true
        store.apply([emulator], [])
        store.apply([emulator, Device(serial: "B", state: .unauthorized, model: nil)], [try phone("B", debugging: true)])
        XCTAssertEqual(store.notice, "Your phone is waiting. Unlock it and tap Allow."); XCTAssertTrue(store.isSettingUp)
        store.apply([emulator, Device(serial: "B", state: .ready, model: "edge")], [try phone("B", debugging: true)])
        XCTAssertEqual(store.selected, "B"); XCTAssertNil(store.notice); XCTAssertFalse(store.isSettingUp)
    }

    func testRemembersThatDebuggingWasOn() throws {
        let store = DeviceStore()
        store.note([try phone("B", debugging: false)]); XCTAssertFalse(store.sawDebugging)
        store.apply([Device(serial: "emulator-5554", state: .ready, model: nil)], []); XCTAssertFalse(store.sawDebugging)
        store.note([try phone("B", debugging: true)]); XCTAssertTrue(store.sawDebugging)
        store.note([]); XCTAssertTrue(store.sawDebugging)
        let listed = DeviceStore()
        listed.apply([Device(serial: "B", state: .unauthorized, model: nil)], []); XCTAssertTrue(listed.sawDebugging)
    }

    func testGuideShowsThePhone() throws {
        let saved = UserDefaults.standard.string(forKey: "phoneBrand")
        defer { UserDefaults.standard.set(saved, forKey: "phoneBrand") }
        let model = AppModel()
        model.devices.locateADB()
        model.devices.note([try phone("B", debugging: false)])
        let view = NSHostingView(rootView: SetupGuide(model: model).frame(width: 700, height: 640))
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 700, height: 640), styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false; window.contentView = view
        RunLoop.main.run(until: Date().addingTimeInterval(0.5))
        XCTAssertEqual(UserDefaults.standard.string(forKey: "phoneBrand"), "Motorola")
        if let folder = ProcessInfo.processInfo.environment["DROIDFERRY_SHOTS"], let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) {
            view.cacheDisplay(in: view.bounds, to: rep)
            try rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: folder + "/guide-usb.png"))
        }
    }
}
