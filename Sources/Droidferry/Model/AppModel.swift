import AppKit
import FerryCore
import Observation

/// Ties the parts together and carries out what the user asks for.
@MainActor @Observable
final class AppModel {
    let devices: DeviceStore
    let browser: BrowserModel
    let transfers = TransferQueue()
    let thumbnails: ThumbnailLoader
    let preview = PreviewController()

    private(set) var recents: [RemoteFile] = []
    private(set) var shortcuts: [String] = []
    private(set) var volumes: [String] = []
    var message: String?
    var showGuide = false

    static let downloads = "/sdcard/Download"
    static let folders = [downloads, "/sdcard/DCIM/Camera", "/sdcard/DCIM/Screenshots", "/sdcard/Pictures/Screenshots",
                          "/sdcard/Pictures", "/sdcard/Movies", "/sdcard/Music", "/sdcard/Documents"]
    private static var macDownloads: URL { FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask)[0] }

    @ObservationIgnored private var previewRequest: UUID?
    @ObservationIgnored private let partials: PartialLog

    init(defaults: UserDefaults = .standard) {
        partials = PartialLog(defaults: defaults)
        devices = DeviceStore()
        browser = BrowserModel(devices: devices, defaults: defaults)
        thumbnails = ThumbnailLoader(devices: devices)
        devices.onChange = { [weak self] in self?.deviceChanged() }
    }

    func start() { PreviewFiles.clear(); devices.start() }
    func shutDown() async { devices.stop(); await transfers.shutDown() }

    private func deviceChanged() {
        recents = []; shortcuts = []; volumes = []
        thumbnails.reset()
        browser.reset()
        refreshRecents()
        guard let c = devices.connection else { return }
        removePartials(c)
        Task {
            async let dirs = c.adb.existing(c.serial, Self.folders)
            async let vols = c.adb.removableVolumes(c.serial)
            let (d, v) = ((try? await dirs) ?? [], (try? await vols) ?? [])
            guard isCurrent(c) else { return }
            shortcuts = d; volumes = v
        }
    }

    /// Finishes the clean-up that an unplugged phone or a crash got in the way of.
    private func removePartials(_ c: Connection) {
        let left = partials.unfinished(c.serial)
        guard !left.isEmpty else { return }
        Task {
            guard (try? await c.adb.recover(c.serial, left)) != nil else { return }
            partials.remove(left, c.serial)
        }
    }

    func isCurrent(_ c: Connection) -> Bool { devices.connection?.serial == c.serial }

    func refresh() { thumbnails.reset(); browser.reload(); browser.refreshCount += 1 }

    func refreshRecents() {
        guard let c = devices.connection else { return }
        Task {
            guard let files = try? await c.adb.recentFiles(c.serial), isCurrent(c) else { return }
            recents = files
        }
    }

    // MARK: Changing files on the phone

    /// Callers take the connection before showing a dialog. The phone can change
    /// while one is open, and the action must never land on a different phone.
    private func edit(_ c: Connection, _ action: @escaping @Sendable (Connection) async throws -> Void) {
        Task {
            do { try await action(c) } catch { message = error.localizedDescription }
            if isCurrent(c) { browser.reload() }
        }
    }

    func newFolder() {
        let dir = browser.path
        guard let c = devices.connection, let name = Prompt.text("New Folder", value: "untitled folder", button: "Create") else { return }
        edit(c) { try await $0.adb.makeDirectory($0.serial, in: dir, name: name) }
    }

    func rename(_ f: RemoteFile) {
        guard let c = devices.connection, let name = Prompt.text("Rename “\(f.name)”", value: f.name, button: "Rename") else { return }
        edit(c) { try await $0.adb.rename($0.serial, f, to: name) }
    }

    func delete(_ files: [RemoteFile]) {
        guard let c = devices.connection, !files.isEmpty else { return }
        let what = files.count == 1 ? "“\(files[0].name)”" : "\(files.count) items"
        guard Prompt.confirm("Delete \(what) from the phone?", detail: "This can’t be undone.", button: "Delete", destructive: true) else { return }
        edit(c) { try await $0.adb.delete($0.serial, files) }
    }

    // MARK: Mac to phone

    /// Uploads to a folder, asking once if any names are already taken.
    func upload(_ urls: [URL], to dir: String) {
        guard let c = devices.connection, !urls.isEmpty else { return }
        upload(urls, to: dir, on: c)
    }

    private func upload(_ urls: [URL], to dir: String, on c: Connection) {
        Task {
            do {
                var taken = Set(try await c.adb.list(c.serial, dir).map { $0.name.lowercased() })
                let clashes = urls.map(\.lastPathComponent).filter { taken.contains($0.lowercased()) }
                let choice = clashes.isEmpty ? .keepBoth : await Prompt.later { Prompt.conflict(clashes) }
                // Uploads still in the queue have claimed their names too.
                let claimed = transfers.all.filter { $0.isActive && $0.destination == c.serial + dir }.map { $0.name.lowercased() }
                if choice == .keepBoth { taken.formUnion(claimed) }
                for p in UploadPlan.make(urls, taken: taken, choice: choice) { send(p, to: dir, c) }
            } catch { message = error.localizedDescription }
        }
    }

    private func send(_ p: UploadPlan, to dir: String, _ c: Connection) {
        let size = (try? p.url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0
        let id = UUID(), partial = UnfinishedUpload(partial: ADB.partialPath(in: dir, id: id), final: Parse.join(dir, p.name)), log = partials
        transfers.add(Transfer(name: p.name, kind: .upload, size: Int64(size), destination: c.serial + dir, work: { progress in
            await log.begin(partial, c.serial)
            do {
                try await c.adb.push(c.serial, local: p.url, toDirectory: dir, name: p.name, replace: p.replace, id: id, progress: progress)
            } catch { await log.end(partial, c.serial, complete: false); throw error }
            await log.end(partial, c.serial, complete: true)
        }, completion: { [weak self] error in
            guard let self, error == nil, isCurrent(c) else { return }
            thumbnails.forgetIDs(c.serial, dir)
            if browser.path == dir { browser.reload() }
            if transfers.activeCount == 0 { refreshRecents() }
        }))
    }

    func pickAndUpload() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true; panel.canChooseDirectories = true; panel.prompt = "Send"
        if panel.runModal() == .OK { upload(panel.urls, to: browser.path) }
    }

    /// Files dropped on the Dock icon or the menu bar icon.
    func quickSend(_ urls: [URL]) {
        guard !urls.isEmpty else { return }
        Task {
            // A drop on the Dock icon can also start the app, which then needs a moment to find the phone.
            for _ in 0..<25 where devices.connection == nil { try? await Task.sleep(for: .milliseconds(200)) }
            guard let c = devices.connection else { message = "Connect a phone first."; return }
            await quickSend(urls, on: c)
        }
    }

    private func quickSend(_ urls: [URL], on c: Connection) async {
        let apks = urls.filter { $0.pathExtension.lowercased() == "apk" }
        var files = urls
        if !apks.isEmpty {
            let title = apks.count == 1 ? "“\(apks[0].lastPathComponent)” is an Android app" : "\(apks.count) of these are Android apps"
            let detail = "Install on \(devices.current?.name ?? "the phone"), or just copy to Downloads?"
            switch await Prompt.later({ Prompt.choose(title, detail: detail, buttons: ["Install", "Copy", "Cancel"]) }) {
            case 0: files.removeAll(where: apks.contains); apks.forEach { install($0, on: c) }
            case 1: break
            default: return
            }
        }
        if !files.isEmpty { upload(files, to: Self.downloads, on: c) }
    }

    private func install(_ apk: URL, on c: Connection) {
        transfers.add(Transfer(name: apk.lastPathComponent, kind: .install, work: { _ in try await c.adb.install(c.serial, apk: apk) }))
    }

    // MARK: Phone to Mac

    func download(_ item: RemoteItem, to url: URL, kind: Transfer.Kind = .download, completion: @escaping (Error?) -> Void = { _ in }) {
        guard let adb = devices.adb else { completion(ADBError.adbNotFound); return }
        transfers.add(Transfer(name: item.file.name, kind: kind, result: url, size: item.file.isDirectory ? 0 : item.file.size, work: { progress in
            try await adb.pull(item.serial, remote: item.file.path, to: url, replace: false, progress: progress)
        }, completion: completion))
    }

    func saveToDownloads(_ files: [RemoteFile]) { save(files.compactMap(browser.item), in: Self.macDownloads, reveal: true) }

    func chooseAndSave(_ files: [RemoteFile]) {
        let items = files.compactMap(browser.item)
        guard !items.isEmpty else { return }
        let panel = NSOpenPanel()
        panel.canChooseFiles = false; panel.canChooseDirectories = true; panel.canCreateDirectories = true
        panel.prompt = "Save Here"; panel.directoryURL = Self.macDownloads
        guard panel.runModal() == .OK, let dir = panel.url else { return }
        save(items, in: dir, reveal: false)
    }

    private func save(_ items: [RemoteItem], in dir: URL, reveal: Bool) {
        // Copies still in the queue have claimed their names too.
        var used = Set(transfers.all.filter(\.isActive).compactMap(\.result)
            .filter { $0.deletingLastPathComponent().path == dir.path }.map { $0.lastPathComponent.lowercased() })
        for item in items {
            let name = Parse.uniqueName(item.file.name) {
                used.contains($0.lowercased()) || FileManager.default.fileExists(atPath: dir.appendingPathComponent($0).path)
            }
            used.insert(name.lowercased())
            let url = dir.appendingPathComponent(name), isLast = item == items.last
            download(item, to: url) { error in
                if error == nil, isLast, reveal { NSWorkspace.shared.activateFileViewerSelecting([url]) }
            }
        }
    }

    // MARK: Opening and previewing

    func open(_ f: RemoteFile) {
        if f.isDirectory { browser.go(f.path) } else { fetchCopy(f) { if let url = $0 { NSWorkspace.shared.open(url) } } }
    }

    func togglePreview() {
        if preview.isVisible { preview.close(); return }
        // Pressing Space again while a preview is loading calls it off.
        if previewRequest != nil {
            previewRequest = nil
            transfers.all.filter { $0.kind == .open && $0.isActive }.forEach(transfers.cancel)
            return
        }
        let files = Array(browser.selected.filter { !$0.isDirectory }.prefix(20))
        guard !files.isEmpty else { return }
        let request = UUID()
        previewRequest = request
        var ready: [String: URL] = [:], finished = 0
        for f in files {
            fetchCopy(f) { [weak self] url in
                guard let self, previewRequest == request else { return }
                ready[f.path] = url
                finished += 1
                guard finished == files.count else { return }
                previewRequest = nil
                if !ready.isEmpty { preview.show(files.compactMap { ready[$0.path] }) }
            }
        }
    }

    /// Copies a file to a temporary place on the Mac, reusing an earlier copy.
    private func fetchCopy(_ f: RemoteFile, then: @escaping (URL?) -> Void) {
        guard let item = browser.item(f) else { then(nil); return }
        do {
            let url = try PreviewFiles.url(for: item)
            if FileManager.default.fileExists(atPath: url.path) { then(url); return }
            download(item, to: url, kind: .open) { [weak self] error in
                if case ADBError.alreadyExists? = error as? ADBError { then(url); return }
                if let error { if !(error is CancellationError) { self?.message = error.localizedDescription }; then(nil); return }
                // Read-only, because edits to this copy would never reach the phone.
                try? FileManager.default.setAttributes([.posixPermissions: 0o444], ofItemAtPath: url.path)
                then(url)
            }
        } catch { message = error.localizedDescription; then(nil) }
    }

    // MARK: adb setup

    func installADB() {
        Task { do { try await devices.installADB() } catch { message = error.localizedDescription } }
    }

    func chooseADB() {
        let panel = NSOpenPanel()
        panel.message = "Choose the adb file inside Android platform-tools."
        panel.showsHiddenFiles = true
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do { try devices.useADB(at: url) } catch { message = error.localizedDescription }
    }
}
