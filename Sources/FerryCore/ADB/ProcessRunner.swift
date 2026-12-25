import Darwin
import Foundation

public struct CommandResult: Sendable {
    public let status: Int32
    public let output: Data
    public let stderr: String
    public var stdout: String { String(decoding: output, as: UTF8.self) }
}

/// Holds bytes read on another queue. The dispatch group orders the accesses.
private final class DataBox: @unchecked Sendable { var data = Data() }

/// Lets a task's cancellation (or a timeout) stop a child process, even if it
/// arrives before the process has launched.
final class ProcessBox: @unchecked Sendable {
    private let lock = NSLock()
    private var process: Process?
    private var stopped = false
    private var expired = false

    var timedOut: Bool { lock.withLock { expired } }

    func launch(_ p: Process) throws {
        try lock.withLock {
            if stopped { throw CancellationError() }
            try p.run()
            process = p
        }
    }

    func stop(timeout: Bool = false) {
        lock.withLock {
            if timeout, process?.isRunning == true { expired = true }
            stopped = true
            if let process, process.isRunning { process.terminate() }
        }
    }
}

enum ProcessRunner {
    static func run(_ executable: URL, _ args: [String], timeout: TimeInterval?,
                    onData: (@Sendable (Data) throws -> Void)? = nil) async throws -> CommandResult {
        let box = ProcessBox()
        let result: CommandResult = try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { cont in
                DispatchQueue.global(qos: .userInitiated).async {
                    let p = Process()
                    let out = Pipe(), err = Pipe()
                    p.executableURL = executable
                    p.arguments = args
                    p.standardInput = FileHandle.nullDevice
                    p.standardOutput = out
                    p.standardError = err
                    do { try box.launch(p) } catch { cont.resume(throwing: error); return }

                    let timer = DispatchWorkItem { box.stop(timeout: true) }
                    if let timeout { DispatchQueue.global().asyncAfter(deadline: .now() + timeout, execute: timer) }

                    // Drain both pipes at once, so a full stderr cannot block stdout.
                    let errors = DataBox()
                    let group = DispatchGroup()
                    DispatchQueue.global().async(group: group) {
                        errors.data = err.fileHandleForReading.readDataToEndOfFile()
                    }
                    var outData = Data()
                    var sinkError: Error?
                    if let onData {
                        while true {
                            let chunk = out.fileHandleForReading.availableData
                            if chunk.isEmpty { break }
                            if sinkError == nil {
                                do { try onData(chunk) } catch { sinkError = error; box.stop() }
                            }
                        }
                    } else {
                        outData = out.fileHandleForReading.readDataToEndOfFile()
                    }
                    group.wait()
                    p.waitUntilExit()
                    timer.cancel()
                    if let sinkError { cont.resume(throwing: sinkError); return }
                    if box.timedOut { cont.resume(throwing: ADBError.timedOut); return }
                    cont.resume(returning: CommandResult(
                        status: p.terminationStatus,
                        output: outData,
                        stderr: String(decoding: errors.data, as: UTF8.self)))
                }
            }
        } onCancel: { box.stop() }
        try Task.checkCancellation()
        return result
    }

    /// Runs a command attached to a pseudo-terminal: adb only reports live
    /// percentages when it believes it is writing to a terminal.
    static func runInTerminal(_ executable: URL, _ args: [String],
                              onOutput: @escaping @Sendable (String) -> Void) async throws -> CommandResult {
        let box = ProcessBox()
        let result: CommandResult = try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { cont in
                DispatchQueue.global(qos: .userInitiated).async {
                    var master: Int32 = -1, slave: Int32 = -1
                    var size = winsize(ws_row: 24, ws_col: 1000, ws_xpixel: 0, ws_ypixel: 0)
                    guard openpty(&master, &slave, nil, nil, &size) == 0 else {
                        cont.resume(throwing: ADBError.failed("Could not open a pseudo-terminal")); return
                    }
                    _ = fcntl(master, F_SETFD, FD_CLOEXEC)
                    let p = Process()
                    let tty = FileHandle(fileDescriptor: slave, closeOnDealloc: false)
                    p.executableURL = executable
                    p.arguments = args
                    p.standardInput = FileHandle.nullDevice
                    p.standardOutput = tty
                    p.standardError = tty
                    var env = ProcessInfo.processInfo.environment
                    env["TERM"] = "xterm-256color"
                    p.environment = env
                    do { try box.launch(p) } catch {
                        close(master); close(slave)
                        cont.resume(throwing: error); return
                    }
                    close(slave)

                    var tail = Data()
                    var buffer = [UInt8](repeating: 0, count: 16384)
                    while true {
                        let n = read(master, &buffer, buffer.count)
                        if n < 0 && errno == EINTR { continue }
                        if n <= 0 { break }
                        let chunk = Data(buffer[0..<n])
                        tail.append(chunk)
                        if tail.count > 32768 { tail = Data(tail.suffix(16384)) }
                        onOutput(String(decoding: chunk, as: UTF8.self))
                    }
                    close(master)
                    p.waitUntilExit()
                    cont.resume(returning: CommandResult(
                        status: p.terminationStatus,
                        output: tail, stderr: ""))
                }
            }
        } onCancel: { box.stop() }
        try Task.checkCancellation()
        return result
    }
}
