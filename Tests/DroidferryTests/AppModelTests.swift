import AppKit
import SwiftUI
import XCTest
@testable import Droidferry
@testable import FerryCore

/// Drives the app's own model and views against the device in DROIDFERRY_TEST_SERIAL.
@MainActor
final class AppModelTests: XCTestCase {
    var model: AppModel!, adb: ADB!, serial = "", tag = "", remote = "", local: URL!

    override func setUp() async throws {
        guard let s = ProcessInfo.processInfo.environment["DROIDFERRY_TEST_SERIAL"], !s.isEmpty else { throw XCTSkip("no device") }
        tag = "droidferry-test-" + UUID().uuidString
        serial = s
        model = AppModel(defaults: UserDefaults(suiteName: tag)!)
        model.start()
        try await wait("devices") { self.model.devices.all.contains { $0.serial == s && $0.state == .ready } }
        model.devices.select(s)
        adb = try XCTUnwrap(model.devices.adb)
        try await adb.makeDirectory(s, in: "/sdcard", name: tag)
        remote = "/sdcard/" + tag
        local = FileManager.default.temporaryDirectory.appendingPathComponent(tag)
        try FileManager.default.createDirectory(at: local, withIntermediateDirectories: true)
        model.browser.go(remote)
    }

    override func tearDown() async throws {
        guard !remote.isEmpty else { return }
        await model.shutDown()
        _ = try await adb.shell(serial, "rm -rf \(remote) /data/local/tmp/\(tag) /sdcard/Download/\(tag).txt")
        try? FileManager.default.removeItem(at: local)
        UserDefaults.standard.removePersistentDomain(forName: tag)
    }

    func wait(_ what: String, _ seconds: Double = 20, _ done: @escaping () -> Bool) async throws {
        let end = Date().addingTimeInterval(seconds)
        while !done() {
            guard Date() < end else {
                // Recorded here because XCTest has reported an unrelated error in place of the one thrown.
                XCTFail("timed out waiting for \(what): \(names.count) files in \(model.browser.path), phone \(model.devices.selected ?? "none"), listed \(model.devices.all.map(\.serial)), message \(model.message ?? "none")")
                throw ADBError.failed("timed out waiting for " + what)
            }
            try await Task.sleep(for: .milliseconds(50))
        }
    }
    var names: [String] { model.browser.sections.flatMap(\.files).map(\.name) }

    func testUploadBrowseDragOutAndShutDown() async throws {
        let a = local.appendingPathComponent("a.txt"), big = local.appendingPathComponent("big.bin")
        try Data("hello".utf8).write(to: a)
        model.upload([a], to: remote)
        try await wait("upload to appear in the list") { self.names == ["a.txt"] }
        XCTAssertEqual(model.transfers.all.map(\.state), [.done])

        // The same path Finder uses when a dragged file is dropped.
        let promise = FilePromise.make(try XCTUnwrap(model.browser.item(model.browser.sections[0].files[0])), model: model)
        let out = local.appendingPathComponent("dropped.txt")
        let written = expectation(description: "promise written")
        promise.filePromiseProvider(promise, writePromiseTo: out) { XCTAssertNil($0); written.fulfill() }
        await fulfillment(of: [written], timeout: 20)
        XCTAssertEqual(try String(contentsOf: out, encoding: .utf8), "hello")

        try await adb.push(serial, local: a, toDirectory: "/sdcard/Download", name: tag + ".txt", replace: false) { _ in }
        model.refreshRecents()
        try await wait("recents") { self.model.recents.contains { $0.name == self.tag + ".txt" } }

        var block = Data(count: 120 << 20)
        block.withUnsafeMutableBytes { arc4random_buf($0.baseAddress!, $0.count) }
        try block.write(to: big)
        model.upload([big], to: remote)
        try await wait("progress") { (self.model.transfers.all.last?.progress ?? 0) > 0 && self.model.transfers.all.last?.name == "big.bin" }
        await model.shutDown()
        XCTAssertEqual(model.transfers.all.last?.state, .cancelled)
        let left = try await adb.shell(serial, "ls -A \(remote)")
        XCTAssertEqual(left.stdout, "a.txt\n", "quitting left a partial file")
    }

    /// As after unplugging the phone in the middle of an upload.
    func testRemovesPartialsLeftByAnUnpluggedPhone() async throws {
        let id = UUID(), partial = ADB.partialPath(in: remote, id: id)
        _ = try await adb.shell(serial, "echo x > '\(partial)'; echo keep > \(remote)/keep.txt")
        let defaults = UserDefaults(suiteName: tag)!, log = PartialLog(defaults: defaults)
        // The second was cut off mid-swap, so its original folder has to come back.
        let swap = ADB.partialPath(in: remote, id: UUID()), old = swap.dropLast(5) + ".old"
        _ = try await adb.shell(serial, "mkdir '\(swap)' '\(old)'; echo original > '\(old)/o.txt'")
        for u in [UnfinishedUpload(partial: partial, final: remote + "/a"), UnfinishedUpload(partial: swap, final: remote + "/folder"),
                  // Anything that is not one of our temporary files must never be removed.
                  UnfinishedUpload(partial: remote + "/keep.txt", final: remote + "/b")] {
            log.begin(u, serial); log.end(u, serial, complete: false)
        }
        let next = AppModel(defaults: defaults)
        next.start()
        try await wait("a phone") { next.devices.connection != nil }
        next.devices.select(serial)
        try await wait("clean-up") { log.unfinished(self.serial).isEmpty }
        let left = try await adb.shell(serial, "ls -A \(remote) && cat \(remote)/folder/o.txt")
        XCTAssertEqual(left.stdout, "folder\nkeep.txt\noriginal\n")
        await next.shutDown()
    }

    func testRetryAfterFailure() async throws {
        let late = local.appendingPathComponent("late.txt")
        model.upload([late], to: remote)
        try await wait("failure") { if case .failed? = self.model.transfers.all.first?.state { true } else { false } }
        try Data("now".utf8).write(to: late)
        model.transfers.retry(model.transfers.all[0])
        try await wait("retry") { self.names == ["late.txt"] }
        XCTAssertEqual(model.transfers.all.map(\.state), [.done])
    }

    func testLargeFolder() async throws {
        // Outside shared storage, where Android would index every file and slow the device down.
        let many = "/data/local/tmp/" + tag
        _ = try await adb.shell(serial, "mkdir \(many) && cd \(many) && i=0; while [ $i -lt 5000 ]; do echo \"IMG_$i.jpg\"; i=$((i+1)); done | xargs touch", timeout: 90)
        let start = Date()
        model.browser.go(many)
        try await wait("5,000 files", 30) { self.model.browser.visibleCount == 5000 }
        let listed = Date()
        for s in Arrangement.Sort.allCases { model.browser.arrangement = Arrangement(sort: s, ascending: false, group: .date) }
        let arranged = Date()
        model.browser.viewMode = .grid
        _ = show(BrowserView(model: model).files, 820, 640)
        print("LARGE FOLDER list \(listed.timeIntervalSince(start))s, one sort \(arranged.timeIntervalSince(listed) / 4)s, grid \(Date().timeIntervalSince(arranged))s")
        XCTAssertLessThan(arranged.timeIntervalSince(listed) / 4, 0.5)
    }

    func testViewsSortGroupAndLoadThumbnails() async throws {
        let photos = local.appendingPathComponent("p")
        try FileManager.default.createDirectory(at: photos.appendingPathComponent("Trip"), withIntermediateDirectories: true)
        for i in 0..<9 {
            let u = photos.appendingPathComponent("IMG_\(i).jpg")
            try Self.scene(i).write(to: u)
            try FileManager.default.setAttributes([.modificationDate: Date().addingTimeInterval(-86400 * Double([0, 0, 0, 1, 1, 4, 5, 15, 70][i]))], ofItemAtPath: u.path)
        }
        try Data("notes".utf8).write(to: photos.appendingPathComponent("notes.txt"))
        try await adb.push(serial, local: photos, toDirectory: remote, name: "p", replace: false) { _ in }
        model.browser.go(remote + "/p")
        try await wait("photos") { self.names.count == 11 }

        model.browser.arrangement = Arrangement(sort: .date, ascending: false, group: .date)
        XCTAssertEqual(model.browser.sections.prefix(3).map(\.title), ["Folders", "Today", "Yesterday"])
        model.browser.selection = [remote + "/p/IMG_3.jpg", remote + "/p/notes.txt"]
        model.browser.filter = "img"
        XCTAssertEqual(model.browser.selected.map(\.name), ["IMG_3.jpg"], "a hidden file stayed selected")
        model.browser.filter = ""

        model.browser.viewMode = .grid
        let grid = show(BrowserView(model: model).files, 820, 640)
        let first = try XCTUnwrap(model.browser.sections[1].files.first { $0.kind == .image })
        let photo = try XCTUnwrap(model.browser.item(first))
        try await wait("thumbnails on screen") { self.model.thumbnails.cached(photo) != nil }
        try await Task.sleep(for: .milliseconds(600))
        try save(grid, "grid.png")

        model.browser.viewMode = .list
        try save(show(BrowserView(model: model).files, 820, 460), "list.png")

        let again = BrowserModel(devices: model.devices, defaults: UserDefaults(suiteName: tag)!)
        XCTAssertEqual(again.arrangement, model.browser.arrangement, "view settings were not remembered")
    }

    private func show(_ view: some View, _ w: Double, _ h: Double) -> NSWindow {
        _ = NSApplication.shared
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: w, height: h), styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: view.background(Color(nsColor: .windowBackgroundColor)))
        window.contentView?.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.2))
        return window
    }

    /// Writes a picture of the view when DROIDFERRY_SHOTS names a folder.
    private func save(_ w: NSWindow, _ file: String) throws {
        guard let dir = ProcessInfo.processInfo.environment["DROIDFERRY_SHOTS"], let v = w.contentView else { return }
        let rep = try XCTUnwrap(v.bitmapImageRepForCachingDisplay(in: v.bounds))
        v.cacheDisplay(in: v.bounds, to: rep)
        try rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: dir + "/" + file))
    }

    /// A simple landscape, different for each index.
    private static func scene(_ i: Int) -> Data {
        let hue = Double(i) / 9, size = NSSize(width: 800, height: 600)
        let image = NSImage(size: size, flipped: false) { r in
            NSGradient(starting: NSColor(hue: hue, saturation: 0.6, brightness: 0.95, alpha: 1), ending: NSColor(hue: hue + 0.08, saturation: 0.3, brightness: 1, alpha: 1))!.draw(in: r, angle: 90)
            NSColor.white.setFill(); NSBezierPath(ovalIn: NSRect(x: 80 + i * 60, y: 360, width: 110, height: 110)).fill()
            NSColor(hue: hue, saturation: 0.7, brightness: 0.4, alpha: 1).setFill()
            let hill = NSBezierPath(); hill.move(to: .zero); hill.line(to: NSPoint(x: 250 + i * 20, y: 330)); hill.line(to: NSPoint(x: 480, y: 120)); hill.line(to: NSPoint(x: 620, y: 260)); hill.line(to: NSPoint(x: 800, y: 0)); hill.fill()
            return true
        }
        return NSBitmapImageRep(data: image.tiffRepresentation!)!.representation(using: .jpeg, properties: [:])!
    }
}
