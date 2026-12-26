import FerryCore
import Foundation
import Observation

/// A phone that is ready to use, and the adb to reach it with.
struct Connection: Sendable {
    let adb: ADB
    let serial: String
}

/// Finds adb and keeps track of which phones are plugged in.
@MainActor @Observable
final class DeviceStore {
    private(set) var adb: ADB?
    private(set) var all: [Device] = []
    private(set) var selected: String?
    /// A phone macOS sees over USB that adb does not list.
    private(set) var unlisted: USBPhone?
    private(set) var isInstallingADB = false
    /// A phone had USB debugging on at some point since the app opened, so quitting reminds about it.
    @ObservationIgnored private(set) var sawDebugging = false
    /// The setup guide is open on top of another device's files.
    var isSettingUp = false
    var hiddenNotice: String?
    @ObservationIgnored var onChange: () -> Void = {}
    @ObservationIgnored private var polling: Task<Void, Never>?

    var current: Device? { all.first { $0.serial == selected } }
    /// Everything adb lists except emulators, which never need setting up.
    var phones: [Device] { all.filter { !$0.serial.hasPrefix("emulator-") } }
    var awaitingApproval: Device? { phones.first { $0.state == .unauthorized } }

    /// What a plugged-in phone still needs, so it isn't hidden behind another device.
    var notice: String? {
        if let unlisted, !unlisted.debuggingOn { return "\(unlisted.name) is plugged in, but USB debugging is off." }
        if awaitingApproval != nil { return "Your phone is waiting. Unlock it and tap Allow." }
        return nil
    }
    var connection: Connection? {
        guard let adb, let current, current.state == .ready else { return nil }
        return Connection(adb: adb, serial: current.serial)
    }

    func start() {
        locateADB()
        polling = Task { [weak self] in
            while !Task.isCancelled {
                await self?.refresh()
                try? await Task.sleep(for: .seconds(2))
            }
        }
    }

    func stop() { polling?.cancel() }

    func select(_ serial: String) {
        guard serial != selected else { return }
        selected = serial
        onChange()
    }

    private func refresh() async {
        let attached = await Task.detached { USBPhone.attached() }.value
        guard let adb, let found = try? await adb.devices() else { return note(attached) }
        apply(found, attached)
    }

    func apply(_ found: [Device], _ attached: [USBPhone]) {
        let before = connection?.serial
        let wasReady = Set(all.filter { $0.state == .ready }.map(\.serial))
        if found != all { all = found }
        note(attached)
        // The phone the user was just setting up is the one they want to see.
        if isSettingUp, let phone = phones.first(where: { $0.state == .ready && !wasReady.contains($0.serial) }) {
            selected = phone.serial
            isSettingUp = false
        }
        if current == nil { selected = found.first?.serial }
        // A phone awaiting approval should not hide one that is ready to use.
        if connection == nil, let ready = found.first(where: { $0.state == .ready }) { selected = ready.serial }
        if connection?.serial != before { onChange() }
    }

    /// Phones with debugging off come first, because those need the user to do something.
    func note(_ attached: [USBPhone]) {
        let missing = attached.filter { phone in !all.contains { $0.serial == phone.serial } }
        let phone = missing.first { !$0.debuggingOn } ?? missing.first
        if phone != unlisted { unlisted = phone }
        if !phones.isEmpty || attached.contains(where: \.debuggingOn) { sawDebugging = true }
    }

    func locateADB() { adb = ADB.locate(custom: UserDefaults.standard.string(forKey: "adbPath")) }

    func installADB() async throws {
        guard !isInstallingADB else { return }
        isInstallingADB = true
        defer { isInstallingADB = false }
        try await PlatformTools.install()
        locateADB()
    }

    func useADB(at url: URL) throws {
        guard url.lastPathComponent == "adb", FileManager.default.isExecutableFile(atPath: url.path) else {
            throw ADBError.failed("That file isn’t adb.")
        }
        UserDefaults.standard.set(url.path, forKey: "adbPath")
        locateADB()
    }
}
