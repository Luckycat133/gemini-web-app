import Darwin
import Foundation

public struct CommandOutput: Sendable {
    public let exitCode: Int32
    public let stdout: String
    public let stderr: String

    public init(exitCode: Int32, stdout: String, stderr: String) {
        self.exitCode = exitCode
        self.stdout = stdout
        self.stderr = stderr
    }
}

public typealias CommandRunner = @Sendable (_ executable: String, _ arguments: [String]) async -> CommandOutput

public enum ModuleManagerError: Error, LocalizedError, Sendable {
    case binaryNotFound(ModuleKind, String)
    case commandFailed(String)

    public var errorDescription: String? {
        switch self {
        case .binaryNotFound(let kind, let path): "\(kind.displayName) binary not found at \(path)"
        case .commandFailed(let detail): detail
        }
    }
}

/// Per-`ModuleManager` stat-keyed cache for CLI `--version` output.
final class BinaryVersionCache: @unchecked Sendable {
    private struct Fingerprint: Equatable { let dev: dev_t; let ino: ino_t; let size: off_t; let mtimeSec: Int; let mtimeNsec: Int }
    private let lock = NSLock()
    private var entries: [String: (fp: Fingerprint, version: String?)] = [:]

    func lookup(path: String) -> (hit: Bool, version: String?) {
        guard let fp = Self.fingerprint(atPath: path) else { return (false, nil) }
        lock.lock(); defer { lock.unlock() }
        guard let e = entries[path], e.fp == fp else { return (false, nil) }
        return (true, e.version)
    }

    func store(path: String, version: String?) {
        guard let fp = Self.fingerprint(atPath: path) else { return }
        lock.lock(); entries[path] = (fp, version); lock.unlock()
    }

    func invalidate(path: String) { lock.lock(); entries.removeValue(forKey: path); lock.unlock() }

    private static func fingerprint(atPath path: String) -> Fingerprint? {
        var st = stat()
        guard stat(path, &st) == 0 else { return nil }
        return Fingerprint(dev: st.st_dev, ino: st.st_ino, size: st.st_size, mtimeSec: st.st_mtimespec.tv_sec, mtimeNsec: st.st_mtimespec.tv_nsec)
    }
}

public struct ModuleManager: Sendable {
    public typealias SyncCommandRunner = @Sendable (_ executable: String, _ arguments: [String]) -> CommandOutput

    public let homeDirectory: URL
    public let launchAgentsDirectory: URL
    public let binDirectory: URL
    public let studioExecutableURL: URL?
    public let uid: UInt32
    public let environment: [String: String]
    let retryBackoffMilliseconds: Int
    let runCommand: CommandRunner
    let syncCommandRunner: SyncCommandRunner?
    private let versionCache = BinaryVersionCache()

    public init(
        homeDirectory: URL? = nil,
        launchAgentsDirectory: URL? = nil,
        binDirectory: URL? = nil,
        studioExecutableURL: URL? = Self.defaultStudioExecutableURL(),
        uid: UInt32 = getuid(),
        environment: [String: String] = ProcessInfo.processInfo.environment,
        retryBackoffMilliseconds: Int = 300,
        runCommand: CommandRunner? = nil,
        syncCommandRunner: SyncCommandRunner? = nil
    ) {
        let home = homeDirectory ?? FileManager.default.homeDirectoryForCurrentUser
        self.homeDirectory = home
        self.launchAgentsDirectory = launchAgentsDirectory ?? home.appendingPathComponent("Library/LaunchAgents")
        self.binDirectory = binDirectory ?? home.appendingPathComponent(".local/bin")
        self.studioExecutableURL = studioExecutableURL
        self.uid = uid
        self.environment = environment
        self.retryBackoffMilliseconds = max(0, retryBackoffMilliseconds)
        self.runCommand = runCommand ?? Self.defaultRunner
        self.syncCommandRunner = syncCommandRunner
    }

    public static func defaultStudioExecutableURL(homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser) -> URL? {
        let fm = FileManager.default
        if Bundle.main.bundleURL.pathExtension == "app", let execURL = Bundle.main.executableURL, fm.isExecutableFile(atPath: execURL.path) {
            return execURL
        }
        let candidates = [
            homeDirectory.appendingPathComponent("Applications/Gemini Web Studio.app/Contents/MacOS/GeminiWebStudio"),
            URL(fileURLWithPath: "/Applications/Gemini Web Studio.app/Contents/MacOS/GeminiWebStudio"),
        ]
        return candidates.first { fm.isExecutableFile(atPath: $0.path) }
    }

    public func binaryURL(for kind: ModuleKind) -> URL {
        switch kind {
        case .api: binDirectory.appendingPathComponent("gemini-web-gateway")
        case .mcp: binDirectory.appendingPathComponent("gemini-web-mcp")
        case .approve: binDirectory.appendingPathComponent("gemini-auto-approve")
        }
    }

    public func plistURL(for kind: ModuleKind) -> URL? {
        kind.launchAgentLabel.map { launchAgentsDirectory.appendingPathComponent("\($0).plist") }
    }

    public func statusAll(precomputedMCPClients: [MCPClientRegistration]? = nil) async -> [ModuleStatus] {
        async let api = status(for: .api)
        async let mcp = status(for: .mcp, precomputedMCPClients: precomputedMCPClients)
        async let approve = status(for: .approve)
        return await [api, mcp, approve]
    }

    public func status(for kind: ModuleKind, precomputedMCPClients: [MCPClientRegistration]? = nil) async -> ModuleStatus {
        let bin = binaryURL(for: kind)
        let installed = FileManager.default.isExecutableFile(atPath: bin.path)

        if kind == .mcp {
            let clients: [MCPClientRegistration] = if let precomputedMCPClients { precomputedMCPClients }
            else { await Task.detached(priority: .utility) { self.detectMCPClients() }.value }
            let registered = clients.filter(\.registered).count
            let detail = installed
                ? "Registered in \(registered) of \(clients.filter(\.detected).count) detected MCP client(s)"
                : "Install gemini-web-mcp CLI into ~/.local/bin first"
            return ModuleStatus(kind: .mcp, binaryPath: installed ? bin.path : nil, binaryInstalled: installed, serviceInstalled: registered > 0, state: installed ? .configured : .notInstalled, detail: detail)
        }

        let plistExists = plistURL(for: kind).map { FileManager.default.fileExists(atPath: $0.path) } ?? false
        async let versionTask: String? = installed ? readBinaryVersion(bin, kind: kind) : nil
        async let probeTask: CommandOutput? = kind.launchAgentLabel.asyncMap { await runCommand("/bin/launchctl", ["print", "gui/\(uid)/\($0)"]) }
        let (version, probe) = await (versionTask, probeTask)
        let parsed: (running: Bool, pid: Int?) = (probe?.exitCode == 0) ? Self.parseLaunchctlPrint(probe!.stdout) : (false, nil)
        let state: ModuleInstallState = parsed.running ? .running : (plistExists ? .stopped : .notInstalled)
        let detail = !installed ? "CLI binary not found at \(bin.path)"
            : (parsed.running ? "Managed by launchd (KeepAlive)"
                : (plistExists ? "LaunchAgent installed but currently stopped" : "Binary ready — click Install Service to enable background LaunchAgent"))
        return ModuleStatus(kind: kind, binaryPath: installed ? bin.path : nil, binaryInstalled: installed, serviceInstalled: plistExists, state: state, pid: parsed.pid, version: version, detail: detail)
    }

    public func perform(_ kind: ModuleKind, action: ModuleAction) async throws -> String {
        if kind == .mcp { return try performMCPAction(action) }
        guard let label = kind.launchAgentLabel, let plist = plistURL(for: kind) else {
            throw ModuleManagerError.commandFailed("Unsupported service module: \(kind.rawValue)")
        }
        let bin = binaryURL(for: kind)
        let target = "gui/\(uid)/\(label)"

        switch action {
        case .install:
            guard FileManager.default.isExecutableFile(atPath: bin.path) else { throw ModuleManagerError.binaryNotFound(kind, bin.path) }
            try writeLaunchAgentPlist(for: kind, to: plist)
            let bootout = await runCommand("/bin/launchctl", ["bootout", target])
            if bootout.exitCode != 0 {
                let err = bootout.stderr
                let benign = err.contains("Could not find service") || err.contains("No such process") || err.contains("No such file or directory")
                let transient = err.contains("Input/output error")
                if !benign && !transient { throw ModuleManagerError.commandFailed("Failed to unload \(kind.displayName): \(err)") }
                do { try await bootstrapWithRetry(plistPath: plist.path) } catch {
                    if transient { throw ModuleManagerError.commandFailed("Failed to unload \(kind.displayName) (Input/output error) and bootstrap failed: \(error.localizedDescription)") }
                    throw error
                }
            } else {
                try await bootstrapWithRetry(plistPath: plist.path)
            }
            if kind == .approve { try await reconcileGatewayApprovalFlag() }
            return "\(kind.displayName) installed and started."

        case .uninstall:
            _ = await runCommand("/bin/launchctl", ["bootout", target])
            if FileManager.default.fileExists(atPath: plist.path) { try FileManager.default.removeItem(at: plist) }
            if kind == .approve { try await reconcileGatewayApprovalFlag() }
            return "\(kind.displayName) service uninstalled (logs and configs preserved)."

        case .start:
            guard FileManager.default.fileExists(atPath: plist.path) else { return try await perform(kind, action: .install) }
            if (await runCommand("/bin/launchctl", ["kickstart", target])).exitCode != 0 {
                let boot = await runCommand("/bin/launchctl", ["bootstrap", "gui/\(uid)", plist.path])
                if boot.exitCode != 0 { throw ModuleManagerError.commandFailed("Failed to start \(kind.displayName): \(boot.stderr)") }
            }
            return "\(kind.displayName) started."

        case .stop:
            let out = await runCommand("/bin/launchctl", ["bootout", target])
            if out.exitCode != 0 && !out.stderr.contains("Could not find service") && !out.stderr.contains("No such process") {
                throw ModuleManagerError.commandFailed("Failed to stop \(kind.displayName): \(out.stderr)")
            }
            return "\(kind.displayName) stopped."

        case .restart:
            if let expected = plistProgramArguments(for: kind)?.first {
                let probe = await runCommand("/bin/launchctl", ["print", target])
                if probe.exitCode == 0, let live = Self.parseLaunchctlProgram(probe.stdout), live != expected {
                    return try await reloadLaunchAgent(for: kind)
                }
            }
            if (await runCommand("/bin/launchctl", ["kickstart", "-k", target])).exitCode != 0 {
                guard FileManager.default.fileExists(atPath: plist.path) else { throw ModuleManagerError.commandFailed("\(kind.displayName) is not installed.") }
                let boot = await runCommand("/bin/launchctl", ["bootstrap", "gui/\(uid)", plist.path])
                if boot.exitCode != 0 { throw ModuleManagerError.commandFailed("Failed to restart \(kind.displayName): \(boot.stderr)") }
            }
            return "\(kind.displayName) restarted."
        }
    }

    private func readBinaryVersion(_ bin: URL, kind: ModuleKind) async -> String? {
        guard kind == .approve || kind == .api else { return nil }
        let cached = versionCache.lookup(path: bin.path)
        if cached.hit { return cached.version }
        let out = await runCommand(bin.path, ["--version"])
        guard out.exitCode == 0 else { return nil }
        let text = out.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
        let version = text.isEmpty ? nil : text.components(separatedBy: .whitespaces).last
        versionCache.store(path: bin.path, version: version)
        return version
    }

    public static func cliPackageSpec(for kind: ModuleKind) -> String {
        switch kind {
        case .api: "git+https://github.com/Luckycat133/gemini-web-gateway.git"
        case .mcp: "git+https://github.com/Luckycat133/gemini-web-mcp.git"
        case .approve: "git+https://github.com/Luckycat133/gemini-auto-approver.git"
        }
    }

    public func resolveUVExecutable() -> String? {
        let candidates = [binDirectory.appendingPathComponent("uv").path, homeDirectory.appendingPathComponent(".cargo/bin/uv").path, "/opt/homebrew/bin/uv", "/usr/local/bin/uv"]
        return candidates.first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    public func installOrUpgradeCLI(kind: ModuleKind) async throws -> String {
        guard let uvPath = resolveUVExecutable() else {
            throw ModuleManagerError.commandFailed("uv not found in ~/.local/bin or /opt/homebrew/bin. Install uv first: curl -LsSf https://astral.sh/uv/install.sh | sh")
        }
        let out = await Self.runProcess(executable: uvPath, arguments: ["tool", "install", "--upgrade", "--force", Self.cliPackageSpec(for: kind)], timeoutSeconds: 180)
        guard out.exitCode == 0 else {
            let err = out.stderr.trimmingCharacters(in: .whitespacesAndNewlines)
            throw ModuleManagerError.commandFailed("Failed to install \(kind.displayName) CLI: \(err.isEmpty ? out.stdout.trimmingCharacters(in: .whitespacesAndNewlines) : err)")
        }
        versionCache.invalidate(path: binaryURL(for: kind).path)
        return "Installed/upgraded \(kind.displayName) CLI into ~/.local/bin."
    }

    public static func defaultRunner(_ executable: String, _ arguments: [String]) async -> CommandOutput {
        await runProcess(executable: executable, arguments: arguments, timeoutSeconds: 30)
    }

    static func runProcess(
        executable: String,
        arguments: [String],
        timeoutSeconds: TimeInterval,
        killGraceSeconds: TimeInterval = 2.0
    ) async -> CommandOutput {
        let exec = await BoundedProcessRunner.run(
            executable: executable, arguments: arguments,
            timeoutSeconds: max(0.1, timeoutSeconds), killGraceSeconds: max(0.1, killGraceSeconds),
            launchFailureExitCode: -1, timeoutExitCode: 124
        )
        return CommandOutput(exitCode: exec.exitCode, stdout: exec.stdout, stderr: exec.stderr)
    }
}

private extension Optional {
    func asyncMap<U>(_ transform: (Wrapped) async -> U) async -> U? {
        guard let self else { return nil }
        return await transform(self)
    }
}
