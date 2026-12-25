import Foundation

public struct ADB: Sendable {
    public let executable: URL
    static let tempPrefix = ".droidferry-"

    public init(executable: URL) { self.executable = executable }

    public static func locate(custom: String? = nil) -> ADB? {
        let env = ProcessInfo.processInfo.environment
        var paths: [String] = []
        if let custom, !custom.isEmpty { paths.append(custom) }
        for key in ["ANDROID_HOME", "ANDROID_SDK_ROOT"] {
            if let root = env[key] { paths.append(root + "/platform-tools/adb") }
        }
        paths.append(PlatformTools.installedADB.path)
        paths += [NSHomeDirectory() + "/Library/Android/sdk/platform-tools/adb",
                  "/opt/homebrew/bin/adb", "/usr/local/bin/adb"]
        paths += (env["PATH"] ?? "").split(separator: ":").map { $0 + "/adb" }
        return paths.first { path in
            var isDir: ObjCBool = false
            return FileManager.default.fileExists(atPath: path, isDirectory: &isDir)
                && !isDir.boolValue && FileManager.default.isExecutableFile(atPath: path)
        }.map { ADB(executable: URL(fileURLWithPath: $0)) }
    }

    public func devices() async throws -> [Device] {
        let r = try await ProcessRunner.run(executable, ["devices", "-l"], timeout: 15)
        guard r.status == 0 else { throw Self.error(r) }
        return Parse.devices(r.stdout)
    }

    func shell(_ serial: String, _ script: String, timeout: TimeInterval = 30) async throws -> CommandResult {
        try await ProcessRunner.run(executable, ["-s", serial, "shell", script], timeout: timeout)
    }

    @discardableResult
    func check(_ serial: String, _ script: String, timeout: TimeInterval = 30) async throws -> String {
        let r = try await shell(serial, script, timeout: timeout)
        guard r.status == 0 else { throw Self.error(r) }
        return r.stdout
    }

    static func error(_ r: CommandResult) -> ADBError {
        let text = (r.stderr.isEmpty ? r.stdout : r.stderr)
            .split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }
            .last { !$0.isEmpty && Parse.progress($0) == nil }
        return .failed(text ?? "adb failed with code \(r.status)")
    }

    /// Runs a script as the shell user, or as the app that owns the files.
    func shell(_ serial: String, _ scope: Scope, _ script: String, timeout: TimeInterval = 30) async throws -> CommandResult {
        try await shell(serial, Self.wrap(scope, script), timeout: timeout)
    }

    static func wrap(_ scope: Scope, _ script: String) throws -> String {
        switch scope {
        case .shared: return script
        case .app(let package):
            guard Parse.isPackageName(package) else { throw ADBError.invalidName(package) }
            return "run-as \(package) sh -c \(Parse.quote(script))"
        }
    }

    func commit(_ serial: String, _ scope: Scope, _ script: String, name: String) async throws {
        let r = try await shell(serial, scope, script, timeout: 600)
        if r.status == 17 { throw ADBError.alreadyExists(name) }
        guard r.status == 0 else { throw Self.error(r) }
    }
}
