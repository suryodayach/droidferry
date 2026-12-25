import FerryCore
import Foundation
import Observation

@MainActor @Observable
final class Transfer: Identifiable {
    enum State: Equatable { case waiting, running, done, cancelled, failed(String) }
    enum Kind { case upload, download, install, open }
    typealias Work = @Sendable (@escaping @Sendable (Double) -> Void) async throws -> Void

    let id = UUID()
    let name: String
    let kind: Kind
    let result: URL?
    /// Zero when unknown, as for folders.
    let size: Int64
    /// The phone and folder an upload is going to.
    let destination: String?
    fileprivate(set) var started: Date?
    fileprivate(set) var progress: Double?
    fileprivate(set) var state = State.waiting
    @ObservationIgnored fileprivate var task: Task<Void, Never>?
    @ObservationIgnored fileprivate let work: Work
    @ObservationIgnored fileprivate let completion: (Error?) -> Void

    var isActive: Bool { state == .waiting || state == .running }

    init(name: String, kind: Kind, result: URL? = nil, size: Int64 = 0, destination: String? = nil, work: @escaping Work, completion: @escaping (Error?) -> Void = { _ in }) {
        self.name = name; self.kind = kind; self.result = result; self.size = size; self.destination = destination; self.work = work; self.completion = completion
    }
}

extension Transfer {
    /// Such as "12 MB of 40 MB, 8 sec left".
    func detail(now: Date = .now) -> String? {
        guard state == .running, let progress, progress > 0 else { return nil }
        var parts: [String] = []
        if size > 0 {
            let done = Int64(Double(size) * progress)
            parts.append("\(done.formatted(.byteCount(style: .file))) of \(size.formatted(.byteCount(style: .file)))")
        } else { parts.append(progress.formatted(.percent.precision(.fractionLength(0)))) }
        // Early estimates swing too wildly to be useful.
        if let started, progress < 1, now.timeIntervalSince(started) > 2 {
            let left = now.timeIntervalSince(started) * (1 - progress) / progress
            parts.append(Duration.seconds(max(left, 1).rounded()).formatted(.units(allowed: [.hours, .minutes, .seconds], width: .abbreviated, maximumUnitCount: 2)) + " left")
        }
        return parts.joined(separator: ", ")
    }
}

/// Runs copies one at a time, because parallel ones compete for the same cable.
/// Opening a file skips the line, so a preview never waits behind a long copy.
@MainActor @Observable
final class TransferQueue {
    private(set) var all: [Transfer] = []
    var activeCount: Int { all.count { $0.isActive } }
    @ObservationIgnored private var awake: NSObjectProtocol?

    func add(_ t: Transfer) {
        all.append(t)
        if t.kind == .open { start(t) } else { startNext() }
    }

    func cancel(_ t: Transfer) {
        if t.state == .waiting { t.state = .cancelled; t.completion(CancellationError()) } else { t.task?.cancel() }
    }

    /// Puts a failed transfer back in the line.
    func retry(_ t: Transfer) {
        guard !t.isActive, t.state != .done else { return }
        t.progress = nil; t.started = nil
        t.state = .waiting
        if t.kind == .open { start(t) } else { startNext() }
    }

    /// Stops the Mac from sleeping halfway through a copy.
    private func updateAwake() {
        if activeCount > 0, awake == nil {
            awake = ProcessInfo.processInfo.beginActivity(options: [.userInitiated, .idleSystemSleepDisabled], reason: "Copying files")
        } else if activeCount == 0, let a = awake {
            ProcessInfo.processInfo.endActivity(a); awake = nil
        }
    }

    func clearFinished() { all.removeAll { !$0.isActive } }

    /// Stops everything and waits for temporary files to be removed.
    func shutDown() async {
        let running = all.filter { $0.state == .running }
        all.filter(\.isActive).forEach(cancel)
        for t in running { await t.task?.value }
    }

    private func startNext() {
        guard !all.contains(where: { $0.state == .running && $0.kind != .open }),
              let t = all.first(where: { $0.state == .waiting }) else { return }
        start(t)
    }

    private func start(_ t: Transfer) {
        t.state = .running
        t.started = .now
        updateAwake()
        t.task = Task {
            let gate = ProgressGate()
            var failure: Error?
            do {
                try await t.work { p in
                    if gate.shouldReport(p) { Task { @MainActor in t.progress = p } }
                }
                t.state = .done
            } catch {
                failure = error
                t.state = error is CancellationError ? .cancelled : .failed(error.localizedDescription)
            }
            t.completion(failure)
            // Opened files are not something to keep a record of.
            if t.kind == .open, t.state == .done || t.state == .cancelled { all.removeAll { $0 === t } }
            startNext()
            updateAwake()
        }
    }
}

/// adb reports progress far more often than the screen needs.
private final class ProgressGate: @unchecked Sendable {
    private let lock = NSLock()
    private var last = -1.0
    func shouldReport(_ p: Double) -> Bool {
        lock.withLock {
            guard p > last, p - last >= 0.01 || p >= 1 else { return false }
            last = p
            return true
        }
    }
}
