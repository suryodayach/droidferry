import Foundation
import IOKit

/// An Android phone macOS can see over USB, whether or not adb can.
public struct USBPhone: Hashable, Sendable {
    public struct Interface: Hashable, Sendable {
        let cls: Int, sub: Int, proto: Int, name: String
        public init(cls: Int, sub: Int, proto: Int, name: String = "") { self.cls = cls; self.sub = sub; self.proto = proto; self.name = name }
        var isADB: Bool { cls == 255 && sub == 66 && proto == 1 }
        var isFileTransfer: Bool { cls == 6 || name.uppercased().contains("MTP") }
    }

    public let name: String
    /// The maker's name as the setup guide lists it, when it is known.
    public let brand: String?
    public let serial: String?
    public let debuggingOn: Bool

    private static let makers: [Int: String?] = [
        0x18d1: "Pixel", 0x04e8: "Samsung", 0x22b8: "Motorola", 0x2717: "Xiaomi / Redmi",
        0x2a70: "OnePlus / Oppo", 0x22d9: "OnePlus / Oppo",
        // Huawei, Sony Xperia, LG, HTC, Vivo, Asus, MediaTek, Qualcomm
        0x12d1: nil, 0x0fce: nil, 0x1004: nil, 0x0bb4: nil, 0x2d95: nil, 0x0b05: nil, 0x0e8d: nil, 0x05c6: nil,
    ]

    /// Returns nil for anything that doesn't look like an Android phone. Some phone makers
    /// also sell drives, and cameras and iPhones offer file transfer, so one sign isn't enough.
    public init?(vendor: Int, product: String?, serial: String?, interfaces: [Interface]) {
        let debugging = interfaces.contains(where: \.isADB)
        let maker = Self.makers[vendor]
        guard debugging || (maker != nil && interfaces.contains(where: \.isFileTransfer)) else { return nil }
        let cleaned = (product ?? "").replacingOccurrences(of: "_", with: " ").trimmingCharacters(in: .whitespacesAndNewlines)
        name = cleaned.isEmpty ? "Android phone" : cleaned
        // Other makers use Google's ID too.
        brand = vendor == 0x18d1 && !cleaned.localizedCaseInsensitiveContains("pixel") ? nil : maker ?? nil
        self.serial = serial
        debuggingOn = debugging
    }

    /// Reads what macOS already knows. It opens no device, so it needs no permission and can't disturb adb.
    public static func attached() -> [USBPhone] {
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOUSBHostDevice"), &iterator) == KERN_SUCCESS else { return [] }
        return entries(iterator).compactMap { device in
            defer { IOObjectRelease(device) }
            guard let vendor = value(device, "idVendor") as? Int else { return nil }
            var children: io_iterator_t = 0
            var interfaces: [Interface] = []
            if IORegistryEntryGetChildIterator(device, kIOServicePlane, &children) == KERN_SUCCESS {
                for child in entries(children) {
                    defer { IOObjectRelease(child) }
                    guard let cls = value(child, "bInterfaceClass") as? Int else { continue }
                    interfaces.append(Interface(cls: cls, sub: value(child, "bInterfaceSubClass") as? Int ?? 0,
                                                proto: value(child, "bInterfaceProtocol") as? Int ?? 0,
                                                name: value(child, "kUSBString") as? String ?? ""))
                }
            }
            return USBPhone(vendor: vendor, product: value(device, "USB Product Name") as? String,
                            serial: value(device, "USB Serial Number") as? String, interfaces: interfaces)
        }
    }

    private static func entries(_ iterator: io_iterator_t) -> [io_object_t] {
        defer { IOObjectRelease(iterator) }
        var all: [io_object_t] = []
        while case let next = IOIteratorNext(iterator), next != 0 { all.append(next) }
        return all
    }

    private static func value(_ entry: io_object_t, _ key: String) -> Any? {
        IORegistryEntryCreateCFProperty(entry, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue()
    }
}
