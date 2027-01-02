import Foundation
import Darwin

public enum ModuleManagerError: Error, LocalizedError, Sendable {
    case binaryNotFound(ModuleKind, String)
    case commandFailed(String)

    public var errorDescription: String? {
        switch self {
        case .binaryNotFound(let kind, let path):
            return "\(kind.displayName) binary not found at \(path)"
        case .commandFailed(let detail):
            return detail
        }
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

    public static func defaultStudioExecutableURL(
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser
    ) -> URL? {
        let fm = FileManager.default
        if Bundle.main.bundleURL.pathExtension == "app",
           let execURL = Bundle.main.executableURL,
           fm.isExecutableFile(atPath: execURL.path) {
            return execURL
        }
        let userAppExec = homeDirectory
            .appendingPathComponent("Applications/Gemini Web Studio.app/Contents/MacOS/GeminiWebStudio")
        if fm.isExecutableFile(atPath: userAppExec.path) {
            return userAppExec
        }
        let sysAppExec = URL(fileURLWithPath: "/Applications/Gemini Web Studio.app/Contents/MacOS/GeminiWebStudio")
        if fm.isExecutableFile(atPath: sysAppExec.path) {
            return sysAppExec
        }
        return nil
    }

    public func binaryURL(for kind: ModuleKind) -> URL {
        switch kind {
        case .api: return binDirectory.appendingPathComponent("gemini-web-gateway")
        case .mcp: return binDirectory.appendingPathComponent("gemini-web-mcp")
        case .approve: return binDirectory.appendingPathComponent("gemini-auto-approve")
        }
    }

    public func plistURL(for kind: ModuleKind) -> URL? {
        guard let label = kind.launchAgentLabel else { return nil }
        return launchAgentsDirectory.appendingPathComponent("\(label).plist")
    }

    public func statusAll(precomputedMCPClients: [MCPClientRegistration]? = nil) async -> [ModuleStatus] {
        async let api = status(for: .api)
        async let mcp = status(for: .mcp, precomputedMCPClients: precomputedMCPClients)
        async let approve = status(for: .approve)
        return await [api, mcp, approve]
    }

    public func status(
        for kind: ModuleKind,
        precomputedMCPClients: [MCPClientRegistration]? = nil
    ) async -> ModuleStatus {
        let bin = binaryURL(for: kind)
        let installed = FileManager.default.isExecutableFile(atPath: bin.path)

        if kind == .mcp {
            let clients: [MCPClientRegistration]
            if let precomputedMCPClients {
                clients = precomputedMCPClients
            } else {
                let manager = self
                clients = await Task.detached(priority: .utility) {
                    manager.detectMCPClients()
                }.value
            }
            let registeredCount = clients.filter(\.registered).count
            let detail = installed
                ? "Registered in \(registeredCount) of \(clients.filter(\.detected).count) detected MCP client(s)"
                : "Install gemini-web-mcp CLI into ~/.local/bin first"
            return ModuleStatus(
                kind: .mcp,
                binaryPath: installed ? bin.path : nil,
                binaryInstalled: installed,
                serviceInstalled: registeredCount > 0,
                state: installed ? .configured : .notInstalled,
                pid: nil,
                version: nil,
                detail: detail
            )
        }

        let plist = plistURL(for: kind)
        let plistExists = plist.map { FileManager.default.fileExists(atPath: $0.path) } ?? false
        async let versionTask: String? = installed ? readBinaryVersion(bin, kind: kind) : nil
        async let probeTask: CommandOutput? = {
            guard let label = kind.launchAgentLabel else { return nil }
            return await runCommand("/bin/launchctl", ["print", "gui/\(uid)/\(label)"])
        }()
        let (version, probe) = await (versionTask, probeTask)
        var pid: Int?
        var running = false
        if let probe, probe.exitCode == 0 {
            let parsed = Self.parseLaunchctlPrint(probe.stdout)
            running = parsed.running
            pid = parsed.pid
        }

        let state: ModuleInstallState
        if running {
            state = .running
        } else if plistExists {
            state = .stopped
        } else {
            state = .notInstalled
        }

        let detail: String? = {
            if !installed { return "CLI binary not found at \(bin.path)" }
            if running { return "Managed by launchd (KeepAlive)" }
            if plistExists { return "LaunchAgent installed but currently stopped" }
            return "Binary ready — click Install Service to enable background LaunchAgent"
        }()

        return ModuleStatus(
            kind: kind,
            binaryPath: installed ? bin.path : nil,
            binaryInstalled: installed,
            serviceInstalled: plistExists,
            state: state,
            pid: pid,
            version: version,
            detail: detail
        )
    }

    public func perform(_ kind: ModuleKind, action: ModuleAction) async throws -> String {
        if kind == .mcp {
            return try performMCPAction(action)
        }
        guard let label = kind.launchAgentLabel, let plist = plistURL(for: kind) else {
            throw ModuleManagerError.commandFailed("Unsupported service module: \(kind.rawValue)")
        }
        let bin = binaryURL(for: kind)
        let domainTarget = "gui/\(uid)/\(label)"

        switch action {
        case .install:
            guard FileManager.default.isExecutableFile(atPath: bin.path) else {
                throw ModuleManagerError.binaryNotFound(kind, bin.path)
            }
            try writeLaunchAgentPlist(for: kind, to: plist)
            let bootout = await runCommand("/bin/launchctl", ["bootout", domainTarget])
            if bootout.exitCode != 0 {
                let stderr = bootout.stderr
                let isBenignMissing = stderr.contains("Could not find service")
                    || stderr.contains("No such process")
                    || stderr.contains("No such file or directory")
                let isTransientIO = stderr.contains("Input/output error")
                if !isBenignMissing && !isTransientIO {
                    throw ModuleManagerError.commandFailed("Failed to unload \(kind.displayName): \(stderr)")
                }
                if isTransientIO {
                    do {
                        try await bootstrapWithRetry(plistPath: plist.path)
                    } catch {
                        throw ModuleManagerError.commandFailed(
                            "Failed to unload \(kind.displayName) (Input/output error) and bootstrap failed: \(error.localizedDescription)"
                        )
                    }
                } else {
                    try await bootstrapWithRetry(plistPath: plist.path)
                }
            } else {
                try await bootstrapWithRetry(plistPath: plist.path)
            }
            if kind == .approve {
                try await reconcileGatewayApprovalFlag()
            }
            return "\(kind.displayName) installed and started."

        case .uninstall:
            _ = await runCommand("/bin/launchctl", ["bootout", domainTarget])
            if FileManager.default.fileExists(atPath: plist.path) {
                try FileManager.default.removeItem(at: plist)
            }
            if kind == .approve {
                try await reconcileGatewayApprovalFlag()
            }
            return "\(kind.displayName) service uninstalled (logs and configs preserved)."

        case .start:
            guard FileManager.default.fileExists(atPath: plist.path) else {
                return try await perform(kind, action: .install)
            }
            let kick = await runCommand("/bin/launchctl", ["kickstart", domainTarget])
            if kick.exitCode != 0 {
                let boot = await runCommand("/bin/launchctl", ["bootstrap", "gui/\(uid)", plist.path])
                if boot.exitCode != 0 {
                    throw ModuleManagerError.commandFailed("Failed to start \(kind.displayName): \(boot.stderr)")
                }
            }
            return "\(kind.displayName) started."

        case .stop:
            let out = await runCommand("/bin/launchctl", ["bootout", domainTarget])
            if out.exitCode != 0 && !out.stderr.contains("Could not find service") && !out.stderr.contains("No such process") {
                throw ModuleManagerError.commandFailed("Failed to stop \(kind.displayName): \(out.stderr)")
            }
            return "\(kind.displayName) stopped."

        case .restart:
            if let expectedProgram = plistProgramArguments(for: kind)?.first {
                let probe = await runCommand("/bin/launchctl", ["print", domainTarget])
                if probe.exitCode == 0,
                   let liveProgram = Self.parseLaunchctlProgram(probe.stdout),
                   liveProgram != expectedProgram {
                    return try await reloadLaunchAgent(for: kind)
                }
            }
            let kick = await runCommand("/bin/launchctl", ["kickstart", "-k", domainTarget])
            if kick.exitCode != 0 {
                guard FileManager.default.fileExists(atPath: plist.path) else {
                    throw ModuleManagerError.commandFailed("\(kind.displayName) is not installed.")
                }
                let boot = await runCommand("/bin/launchctl", ["bootstrap", "gui/\(uid)", plist.path])
                if boot.exitCode != 0 {
                    throw ModuleManagerError.commandFailed("Failed to restart \(kind.displayName): \(boot.stderr)")
                }
            }
            return "\(kind.displayName) restarted."
        }
    }

    private func readBinaryVersion(_ bin: URL, kind: ModuleKind) async -> String? {
        guard kind == .approve || kind == .api else { return nil }
        let cached = versionCache.lookup(path: bin.path)
        if cached.hit {
            return cached.version
        }
        let out = await runCommand(bin.path, ["--version"])
        guard out.exitCode == 0 else { return nil }
        let text = out.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
        let version = text.isEmpty ? nil : text.components(separatedBy: .whitespaces).last
        versionCache.store(path: bin.path, version: version)
        return version
    }

    public static func cliPackageSpec(for kind: ModuleKind) -> String {
        switch kind {
        case .api: return "git+https://github.com/Luckycat133/gemini-web-gateway.git"
        case .mcp: return "git+https://github.com/Luckycat133/gemini-web-mcp.git"
        case .approve: return "git+https://github.com/Luckycat133/gemini-auto-approver.git"
        }
    }

    public func resolveUVExecutable() -> String? {
        let fm = FileManager.default
        let candidates = [
            binDirectory.appendingPathComponent("uv").path,
            homeDirectory.appendingPathComponent(".cargo/bin/uv").path,
            "/opt/homebrew/bin/uv",
            "/usr/local/bin/uv",
        ]
        return candidates.first { fm.isExecutableFile(atPath: $0) }
    }

    /// Install or upgrade the underlying Python CLI tool into ~/.local/bin via `uv tool install`.
    public func installOrUpgradeCLI(kind: ModuleKind) async throws -> String {
        guard let uvPath = resolveUVExecutable() else {
            throw ModuleManagerError.commandFailed(
                "uv not found in ~/.local/bin or /opt/homebrew/bin. Install uv first: curl -LsSf https://astral.sh/uv/install.sh | sh"
            )
        }
        let spec = Self.cliPackageSpec(for: kind)
        let args = ["tool", "install", "--upgrade", "--force", spec]
        let out = await Self.runProcess(executable: uvPath, arguments: args, timeoutSeconds: 180)
        if out.exitCode != 0 {
            let detail = out.stderr.trimmingCharacters(in: .whitespacesAndNewlines)
            let fallback = out.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
            throw ModuleManagerError.commandFailed(
                "Failed to install \(kind.displayName) CLI: \(detail.isEmpty ? fallback : detail)"
            )
        }
        versionCache.invalidate(path: binaryURL(for: kind).path)
        return "Installed/upgraded \(kind.displayName) CLI into ~/.local/bin."
    }

}
