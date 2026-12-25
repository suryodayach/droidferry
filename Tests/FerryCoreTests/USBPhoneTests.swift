import XCTest
@testable import FerryCore

final class USBPhoneTests: XCTestCase {
    private let adb = USBPhone.Interface(cls: 255, sub: 66, proto: 1, name: "ADB Interface")
    private let mtp = USBPhone.Interface(cls: 6, sub: 1, proto: 1, name: "MTP")

    func testDebuggingOnAndOff() throws {
        let on = try XCTUnwrap(USBPhone(vendor: 0x22b8, product: "motorola edge 60 pro", serial: "S", interfaces: [adb]))
        XCTAssertTrue(on.debuggingOn)
        let off = try XCTUnwrap(USBPhone(vendor: 0x22b8, product: "motorola edge 60 pro", serial: "S", interfaces: [mtp]))
        XCTAssertFalse(off.debuggingOn)
        XCTAssertEqual(off.name, "motorola edge 60 pro"); XCTAssertEqual(off.brand, "Motorola")
    }

    func testNamesAndBrands() {
        XCTAssertEqual(USBPhone(vendor: 0x04e8, product: "SAMSUNG_Android", serial: nil, interfaces: [mtp])?.name, "SAMSUNG Android")
        XCTAssertEqual(USBPhone(vendor: 0x18d1, product: "Pixel 9", serial: nil, interfaces: [mtp])?.brand, "Pixel")
        XCTAssertEqual(USBPhone(vendor: 0x18d1, product: " ", serial: nil, interfaces: [mtp]), USBPhone(vendor: 0x12d1, product: nil, serial: nil, interfaces: [mtp]))
    }

    func testOtherDevicesAreIgnored() {
        let storage = USBPhone.Interface(cls: 8, sub: 6, proto: 80), still = USBPhone.Interface(cls: 6, sub: 1, proto: 1)
        XCTAssertNil(USBPhone(vendor: 0x04e8, product: "Portable SSD T7", serial: nil, interfaces: [storage]))
        XCTAssertNil(USBPhone(vendor: 0x05ac, product: "iPhone", serial: nil, interfaces: [still]))
        XCTAssertNil(USBPhone(vendor: 0x054c, product: "Sony camera", serial: nil, interfaces: [still]))
    }

    func testScanIsQuick() {
        let start = Date(), found = USBPhone.attached()
        XCTAssertLessThan(Date().timeIntervalSince(start), 1)
        print("USB SCAN \(found.map { "\($0.name), debugging \($0.debuggingOn)" }) in \(Date().timeIntervalSince(start))s")
    }
}
