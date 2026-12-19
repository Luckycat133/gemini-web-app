import Foundation
import Darwin

public struct CommandOutput: Sendable, Equatable {
    public let exitCode: Int32
    public let stdout: String
    public let stderr: String

    public init(exitCode: Int32, stdout: String, stderr: String) {
        self.exitCode = exitCode
        self.stdout = stdout
        self.stderr = stderr
    }
}

public typealias CommandRunner = @Sendable (String, [String]) async -> CommandOutput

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
    public let homeDirectory: URL
    public let launchAgentsDirectory: URL
    public let binDirectory: URL
    public let studioExecutableURL: URL?
    public let uid: UInt32
    private let retryBackoffMilliseconds: Int
    private let runCommand: CommandRunner

    public init(
        homeDirectory: URL? = nil,
        launchAgentsDirectory: URL? = nil,
        binDirectory: URL? = nil,
        studioExecutableURL: URL? = Self.defaultStudioExecutableURL(),
        uid: UInt32 = getuid(),
        retryBackoffMilliseconds: Int = 300,
        runCommand: CommandRunner? = nil
    ) {
        let home = homeDirectory ?? FileManager.default.homeDirectoryForCurrentUser
        self.homeDirectory = home
        self.launchAgentsDirectory = launchAgentsDirectory ?? home.appendingPathComponent("Library/LaunchAgents")
        self.binDirectory = binDirectory ?? home.appendingPathComponent(".local/bin")
        self.studioExecutableURL = studioExecutableURL
        self.uid = uid
        self.retryBackoffMilliseconds = max(0, retryBackoffMilliseconds)
        self.runCommand = runCommand ?? Self.defaultRunner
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

    public static let defaultRunner: CommandRunner = { executable, arguments in
        await runProcess(executable: executable, arguments: arguments)
    }

    internal static func runProcess(
        executable: String,
        arguments: [String],
        timeoutSeconds: TimeInterval = 30,
        killGraceSeconds: TimeInterval = 3
    ) async -> CommandOutput {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let proc = Process()
                proc.executableURL = URL(fileURLWithPath: executable)
                proc.arguments = arguments
                var env = ProcessInfo.processInfo.environment
                let home = NSHomeDirectory()
                let basePath = env["PATH"] ?? "/usr/bin:/bin:/usr/sbin:/sbin"
                env["PATH"] = "\(home)/.local/bin:/opt/homebrew/bin:/usr/local/bin:\(basePath)"
                proc.environment = env
                proc.standardInput = FileHandle.nullDevice
                let outPipe = Pipe()
                let errPipe = Pipe()
                proc.standardOutput = outPipe
                proc.standardError = errPipe

                final class RunnerState: @unchecked Sendable {
                    private let lock = NSLock()
                    private var _finished = false
                    private var _sigkillWork: DispatchWorkItem?
                    private var _outClosed = false
                    private var _errClosed = false
                    private var _outData = Data()
                    private var _errData = Data()

                    func beginTimeout(isRunning: () -> Bool, killItem: DispatchWorkItem) -> Bool {
                        lock.lock()
                        defer { lock.unlock() }
                        guard !_finished, isRunning() else { return false }
                        _sigkillWork = killItem
                        return true
                    }

                    func markFinished() {
                        lock.lock()
                        _finished = true
                        let item = _sigkillWork
                        _sigkillWork = nil
                        lock.unlock()
                        item?.cancel()
                    }

                    var isFinished: Bool {
                        lock.lock()
                        defer { lock.unlock() }
                        return _finished
                    }

                    func appendOut(_ chunk: Data) {
                        lock.lock()
                        _outData.append(chunk)
                        lock.unlock()
                    }

                    func appendErr(_ chunk: Data) {
                        lock.lock()
                        _errData.append(chunk)
                        lock.unlock()
                    }

                    func markOutEOF() -> Bool {
                        lock.lock()
                        defer { lock.unlock() }
                        if _outClosed { return false }
                        _outClosed = true
                        return true
                    }

                    func markErrEOF() -> Bool {
                        lock.lock()
                        defer { lock.unlock() }
                        if _errClosed { return false }
                        _errClosed = true
                        return true
                    }

                    func snapshotOutputs() -> (out: Data, err: Data) {
                        lock.lock()
                        defer { lock.unlock() }
                        return (_outData, _errData)
                    }
                }

                let state = RunnerState()
                let killQueue = DispatchQueue.global(qos: .utility)
                let timeoutWork = DispatchWorkItem {
                    let childPID = proc.processIdentifier
                    let killItem = DispatchWorkItem {
                        if !state.isFinished && proc.isRunning && childPID > 0 {
                            kill(childPID, SIGKILL)
                        }
                    }
                    guard state.beginTimeout(isRunning: { proc.isRunning }, killItem: killItem) else {
                        return
                    }
                    proc.terminate()
                    killQueue.asyncAfter(deadline: .now() + max(0.1, killGraceSeconds), execute: killItem)
                }

                do {
                    try proc.run()
                } catch {
                    continuation.resume(returning: CommandOutput(exitCode: -1, stdout: "", stderr: error.localizedDescription))
                    return
                }

                killQueue.asyncAfter(deadline: .now() + max(0.1, timeoutSeconds), execute: timeoutWork)

                let group = DispatchGroup()
                let outHandle = outPipe.fileHandleForReading
                let errHandle = errPipe.fileHandleForReading
                group.enter()
                group.enter()

                outHandle.readabilityHandler = { handle in
                    let chunk = handle.availableData
                    if chunk.isEmpty {
                        handle.readabilityHandler = nil
                        if state.markOutEOF() {
                            group.leave()
                        }
                    } else {
                        state.appendOut(chunk)
                    }
                }
                errHandle.readabilityHandler = { handle in
                    let chunk = handle.availableData
                    if chunk.isEmpty {
                        handle.readabilityHandler = nil
                        if state.markErrEOF() {
                            group.leave()
                        }
                    } else {
                        state.appendErr(chunk)
                    }
                }

                proc.waitUntilExit()
                timeoutWork.cancel()
                state.markFinished()

                if group.wait(timeout: .now() + 1.0) == .timedOut {
                    outHandle.readabilityHandler = nil
                    errHandle.readabilityHandler = nil
                    if state.markOutEOF() {
                        group.leave()
                    }
                    if state.markErrEOF() {
                        group.leave()
                    }
                }

                let outputs = state.snapshotOutputs()
                let out = String(decoding: outputs.out, as: UTF8.self)
                let err = String(decoding: outputs.err, as: UTF8.self)
                continuation.resume(returning: CommandOutput(exitCode: proc.terminationStatus, stdout: out, stderr: err))
            }
        }
    }

    public func binaryURL(for kind: ModuleKind) -> URL {
        switch kind {
        case .api: return binDirectory.appendingPathComponent("gemini-web-gateway")
        case .mcp: return binDirectory.appendingPathComponent("gemini-web-mcp")
        case .approve: return binDirectory.appendingPathComponent("gemini-auto-approve")
        }
    }

    public static let cookieRefreshLabel = "com.gemini-web-mcp.cookie-refresh"

    public func cookieRefreshPlistURL() -> URL {
        launchAgentsDirectory.appendingPathComponent("\(Self.cookieRefreshLabel).plist")
    }

    public func cookieRefreshLogURL() -> URL {
        homeDirectory.appendingPathComponent(".local/state/crouter/logs/gemini-cookie-refresh.log")
    }

    /// Writes the on-demand `--once` cookie-refresh LaunchAgent plist with log output routed to
    /// `~/.local/state/crouter/logs/gemini-cookie-refresh.log` instead of `/dev/null`.
    public func writeCookieRefreshLaunchAgentPlist(to url: URL? = nil) throws {
        let targetURL = url ?? cookieRefreshPlistURL()
        guard let studioExec = studioExecutableURL else {
            throw ModuleManagerError.commandFailed("Gemini Web Studio executable not found for cookie-refresh LaunchAgent.")
        }
        try FileManager.default.createDirectory(
            at: targetURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        let logURL = cookieRefreshLogURL()
        try FileManager.default.createDirectory(
            at: logURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        let pathEnv = "\(binDirectory.path):/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
        let dict: [String: Any] = [
            "Label": Self.cookieRefreshLabel,
            "ProgramArguments": [studioExec.path, "--once"],
            "EnvironmentVariables": [
                "HOME": homeDirectory.path,
                "PATH": pathEnv,
            ],
            "LimitLoadToSessionType": "Aqua",
            "ProcessType": "Background",
            "RunAtLoad": false,
            "KeepAlive": false,
            "StandardOutPath": logURL.path,
            "StandardErrorPath": logURL.path,
        ]
        let data = try PropertyListSerialization.data(fromPropertyList: dict, format: .xml, options: 0)
        try data.write(to: targetURL, options: [.atomic])
    }

    public func plistURL(for kind: ModuleKind) -> URL? {
        guard let label = kind.launchAgentLabel else { return nil }
        return launchAgentsDirectory.appendingPathComponent("\(label).plist")
    }

    public func isApproverUsingStudioHost() -> Bool {
        guard let args = plistProgramArguments(for: .approve) else {
            return false
        }
        return args.contains("--run-approver")
    }

    /// Verifies both the LaunchAgent plist on disk AND the live `launchctl` program (if loaded)
    /// so stale launchd jobs running an older binary after a plist rewrite are surfaced accurately.
    public func isApproverUsingStudioHostLive() async -> Bool {
        guard isApproverUsingStudioHost(),
              let expectedProgram = plistProgramArguments(for: .approve)?.first,
              let label = ModuleKind.approve.launchAgentLabel
        else {
            return false
        }
        let probe = await runCommand("/bin/launchctl", ["print", "gui/\(uid)/\(label)"])
        if probe.exitCode == 0,
           let liveProgram = Self.parseLaunchctlProgram(probe.stdout),
           liveProgram != expectedProgram {
            return false
        }
        return true
    }

    private func plistProgramArguments(for kind: ModuleKind) -> [String]? {
        guard let plist = plistURL(for: kind),
              let data = try? Data(contentsOf: plist),
              let dict = (try? PropertyListSerialization.propertyList(from: data, format: nil)) as? [String: Any],
              let args = dict["ProgramArguments"] as? [String],
              !args.isEmpty
        else {
            return nil
        }
        return args
    }

    public func statusAll() async -> [ModuleStatus] {
        var results: [ModuleStatus] = []
        for kind in ModuleKind.allCases {
            results.append(await status(for: kind))
        }
        return results
    }

    public func status(for kind: ModuleKind) async -> ModuleStatus {
        let bin = binaryURL(for: kind)
        let installed = FileManager.default.isExecutableFile(atPath: bin.path)
        let version = installed ? await readBinaryVersion(bin, kind: kind) : nil

        if kind == .mcp {
            let clients = detectMCPClients()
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
                version: version,
                detail: detail
            )
        }

        let plist = plistURL(for: kind)
        let plistExists = plist.map { FileManager.default.fileExists(atPath: $0.path) } ?? false
        var pid: Int?
        var running = false
        if let label = kind.launchAgentLabel {
            let probe = await runCommand("/bin/launchctl", ["print", "gui/\(uid)/\(label)"])
            if probe.exitCode == 0 {
                let parsed = Self.parseLaunchctlPrint(probe.stdout)
                running = parsed.running
                pid = parsed.pid
            }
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
            _ = await runCommand("/bin/launchctl", ["bootout", domainTarget])
            try await bootstrapWithRetry(plistPath: plist.path)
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

    /// Fully reloads a LaunchAgent from disk via `bootout` + `bootstrap` so updated `ProgramArguments` take effect.
    public func reloadLaunchAgent(for kind: ModuleKind) async throws -> String {
        guard let label = kind.launchAgentLabel, let plist = plistURL(for: kind) else {
            throw ModuleManagerError.commandFailed("Unsupported service module: \(kind.rawValue)")
        }
        guard FileManager.default.fileExists(atPath: plist.path) else {
            throw ModuleManagerError.commandFailed("\(kind.displayName) is not installed.")
        }
        let domainTarget = "gui/\(uid)/\(label)"
        _ = await runCommand("/bin/launchctl", ["bootout", domainTarget])
        try await bootstrapWithRetry(plistPath: plist.path)
        return "\(kind.displayName) reloaded."
    }

    public func writeLaunchAgentPlist(for kind: ModuleKind, to url: URL) throws {
        let dir = url.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

        let pathEnv = "\(binDirectory.path):/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
        let logsDir = homeDirectory.appendingPathComponent(".local/state/crouter/logs")
        try FileManager.default.createDirectory(at: logsDir, withIntermediateDirectories: true)

        var existingPlistDict: [String: Any]?
        var existingEnv: [String: String] = [:]
        if let existingData = try? Data(contentsOf: url) {
            let backup = url.appendingPathExtension("bak")
            if !FileManager.default.fileExists(atPath: backup.path) {
                try existingData.write(to: backup, options: [.atomic])
            }
            if let existingPlist = try? PropertyListSerialization.propertyList(from: existingData, format: nil) as? [String: Any] {
                existingPlistDict = existingPlist
                if let env = existingPlist["EnvironmentVariables"] as? [String: String] {
                    existingEnv = env
                }
            }
        }

        let dict: [String: Any]
        switch kind {
        case .api:
            let logFile = logsDir.appendingPathComponent("gemini-web-api.log").path
            let approverInstalled = plistURL(for: .approve).map { FileManager.default.fileExists(atPath: $0.path) } ?? false
            var env = existingEnv
            env["HOME"] = homeDirectory.path
            env["PATH"] = pathEnv
            env["PYTHONUNBUFFERED"] = "1"
            env["GEMINI_AUTO_REFRESH"] = env["GEMINI_AUTO_REFRESH"] ?? "true"
            env["GEMINI_BROWSER_AUTO_LOAD"] = env["GEMINI_BROWSER_AUTO_LOAD"] ?? "true"
            env["GEMINI_CHAT_RETENTION_SECONDS"] = env["GEMINI_CHAT_RETENTION_SECONDS"] ?? "0"
            env["GEMINI_API_UPSTREAM_TIMEOUT"] = env["GEMINI_API_UPSTREAM_TIMEOUT"] ?? "180"
            env["GEMINI_TASK_PREFER_CONVERSATION_ALLOW"] = env["GEMINI_TASK_PREFER_CONVERSATION_ALLOW"] ?? "true"
            env["GEMINI_TASK_MAC_APP_APPROVALS"] = approverInstalled ? "false" : "true"
            env["GEMINI_COOKIE_PATH"] = env["GEMINI_COOKIE_PATH"] ?? homeDirectory.appendingPathComponent(".local/state/gemini-web-mcp/cookies").path
            env["GEMINI_OPERATION_DB_PATH"] = env["GEMINI_OPERATION_DB_PATH"] ?? homeDirectory.appendingPathComponent(".local/state/gemini-web-mcp/dsh/operations.sqlite3").path
            env["GEMINI_CLEANUP_DB_PATH"] = env["GEMINI_CLEANUP_DB_PATH"] ?? homeDirectory.appendingPathComponent(".local/state/gemini-web-mcp/dsh/cleanup.sqlite3").path
            let defaultProgramArgs = [
                binaryURL(for: .api).path,
                "--host", "127.0.0.1",
                "--port", "18090",
                "--log-level", "warning",
            ]
            let existingProgramArgs = (existingPlistDict?["ProgramArguments"] as? [String]).flatMap { $0.isEmpty ? nil : $0 }
            dict = [
                "Label": kind.launchAgentLabel!,
                "ProgramArguments": existingProgramArgs ?? defaultProgramArgs,
                "EnvironmentVariables": env,
                "LimitLoadToSessionType": "Aqua",
                "ProcessType": "Interactive",
                "RunAtLoad": true,
                "KeepAlive": true,
                "ThrottleInterval": 5,
                "StandardOutPath": logFile,
                "StandardErrorPath": logFile,
            ]
        case .approve:
            let logFile = logsDir.appendingPathComponent("gemini-auto-approver.log").path
            let cfgPath = homeDirectory.appendingPathComponent(".config/gemini-auto-approver/config.json").path
            var env = existingEnv
            env["HOME"] = homeDirectory.path
            env["PATH"] = pathEnv
            env["PYTHONUNBUFFERED"] = "1"
            let programArgs: [String]
            if let studioExec = studioExecutableURL {
                programArgs = [studioExec.path, "--run-approver", "--config", cfgPath]
            } else {
                programArgs = [binaryURL(for: .approve).path, "watch", "--config", cfgPath]
            }
            dict = [
                "Label": kind.launchAgentLabel!,
                "ProgramArguments": programArgs,
                "EnvironmentVariables": env,
                "LimitLoadToSessionType": "Aqua",
                "ProcessType": "Interactive",
                "RunAtLoad": true,
                "KeepAlive": true,
                "ThrottleInterval": 5,
                "StandardOutPath": logFile,
                "StandardErrorPath": logFile,
            ]
        case .mcp:
            return
        }

        let data = try PropertyListSerialization.data(fromPropertyList: dict, format: .xml, options: 0)
        try data.write(to: url, options: [.atomic])
    }

    private func bootstrapWithRetry(
        plistPath: String,
        maxRetries: Int = 5
    ) async throws {
        let retries = max(0, maxRetries)
        var lastOutput = CommandOutput(exitCode: -1, stdout: "", stderr: "")
        for attempt in 0...retries {
            let boot = await runCommand("/bin/launchctl", ["bootstrap", "gui/\(uid)", plistPath])
            if boot.exitCode == 0 {
                return
            }
            lastOutput = boot
            if attempt < retries && retryBackoffMilliseconds > 0 {
                try? await Task.sleep(for: .milliseconds(retryBackoffMilliseconds))
            }
        }
        let errText = lastOutput.stderr.trimmingCharacters(in: .whitespacesAndNewlines)
        let outText = lastOutput.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
        let reason = !errText.isEmpty ? errText : (!outText.isEmpty ? outText : "exit \(lastOutput.exitCode)")
        throw ModuleManagerError.commandFailed("launchctl bootstrap failed: \(reason)")
    }

    private func reconcileGatewayApprovalFlag() async throws {
        guard let apiPlist = plistURL(for: .api),
              FileManager.default.fileExists(atPath: apiPlist.path)
        else { return }
        let apiStatus = await status(for: .api)
        let approverInstalled = plistURL(for: .approve).map { FileManager.default.fileExists(atPath: $0.path) } ?? false
        if let existingData = try? Data(contentsOf: apiPlist),
           var existingDict = (try? PropertyListSerialization.propertyList(from: existingData, format: nil)) as? [String: Any] {
            let backup = apiPlist.appendingPathExtension("bak")
            if !FileManager.default.fileExists(atPath: backup.path) {
                try existingData.write(to: backup, options: [.atomic])
            }
            var env = (existingDict["EnvironmentVariables"] as? [String: String]) ?? [:]
            env["GEMINI_TASK_MAC_APP_APPROVALS"] = approverInstalled ? "false" : "true"
            existingDict["EnvironmentVariables"] = env
            let updatedData = try PropertyListSerialization.data(fromPropertyList: existingDict, format: .xml, options: 0)
            try updatedData.write(to: apiPlist, options: [.atomic])
        } else {
            guard FileManager.default.isExecutableFile(atPath: binaryURL(for: .api).path) else { return }
            try writeLaunchAgentPlist(for: .api, to: apiPlist)
        }
        if apiStatus.state == .running, let apiLabel = ModuleKind.api.launchAgentLabel {
            let target = "gui/\(uid)/\(apiLabel)"
            _ = await runCommand("/bin/launchctl", ["bootout", target])
            try await bootstrapWithRetry(plistPath: apiPlist.path)
        }
    }

    public func detectMCPClients() -> [MCPClientRegistration] {
        let candidates: [(String, String, URL)] = [
            ("claude-code", "Claude Code", homeDirectory.appendingPathComponent(".claude.json")),
            ("claude-desktop", "Claude Desktop", homeDirectory.appendingPathComponent("Library/Application Support/Claude/claude_desktop_config.json")),
            ("antigravity", "Antigravity", homeDirectory.appendingPathComponent(".gemini/antigravity/mcp_config.json")),
            ("cursor", "Cursor", homeDirectory.appendingPathComponent(".cursor/mcp.json")),
        ]
        return candidates.map { id, name, url in
            let detected = FileManager.default.fileExists(atPath: url.path)
            var registered = false
            if detected,
               let data = try? Data(contentsOf: url),
               let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let servers = json["mcpServers"] as? [String: Any] {
                registered = servers.contains { Self.isGeminiWebMCPEntry(key: $0.key, value: $0.value) }
            }
            return MCPClientRegistration(
                id: id,
                name: name,
                configPath: url.path,
                detected: detected,
                registered: registered
            )
        }
    }

    public func mcpConfigSnippet() -> String {
        let binPath = binaryURL(for: .mcp).path
        return """
        {
          "mcpServers": {
            "gemini-web-mcp": {
              "command": "\(binPath)",
              "args": []
            }
          }
        }
        """
    }

    private static func isGeminiWebMCPEntry(key: String, value: Any) -> Bool {
        let lowKey = key.lowercased()
        if lowKey == "gemini-web-mcp" || lowKey == "gemini-web" {
            return true
        }
        if let dict = value as? [String: Any] {
            if let cmd = dict["command"] as? String, cmd.lowercased().contains("gemini-web-mcp") {
                return true
            }
            if let args = dict["args"] as? [String],
               args.contains(where: { $0.lowercased().contains("gemini-web-mcp") }) {
                return true
            }
        }
        return false
    }

    private func performMCPAction(_ action: ModuleAction) throws -> String {
        let bin = binaryURL(for: .mcp)
        let clients = detectMCPClients().filter(\.detected)
        switch action {
        case .install:
            guard FileManager.default.isExecutableFile(atPath: bin.path) else {
                throw ModuleManagerError.binaryNotFound(.mcp, bin.path)
            }
            if clients.isEmpty {
                throw ModuleManagerError.commandFailed(
                    "No supported MCP client config files detected (Claude Code, Claude Desktop, Antigravity, Cursor). Use \"View JSON Snippet\" to configure manually."
                )
            }
            var updated = 0
            var alreadyRegistered = 0
            var parseErrors: [String] = []
            for client in clients {
                if client.registered {
                    alreadyRegistered += 1
                    continue
                }
                let url = URL(fileURLWithPath: client.configPath)
                let data: Data
                do {
                    data = try Data(contentsOf: url)
                } catch {
                    parseErrors.append("\(client.name): \(error.localizedDescription)")
                    continue
                }
                guard var root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
                    parseErrors.append("\(client.name): invalid JSON object in \(url.lastPathComponent)")
                    continue
                }
                let backup = url.appendingPathExtension("bak")
                if !FileManager.default.fileExists(atPath: backup.path) {
                    try data.write(to: backup, options: [.atomic])
                }
                var servers = (root["mcpServers"] as? [String: Any]) ?? [:]
                servers["gemini-web-mcp"] = ["command": bin.path, "args": []]
                root["mcpServers"] = servers
                let out = try JSONSerialization.data(withJSONObject: root, options: [.prettyPrinted, .sortedKeys])
                try out.write(to: url, options: [.atomic])
                updated += 1
            }
            if updated > 0 {
                if parseErrors.isEmpty {
                    return "Registered gemini-web-mcp in \(updated) MCP client(s)."
                }
                return "Registered gemini-web-mcp in \(updated) MCP client(s); skipped \(parseErrors.count) with JSON errors (\(parseErrors.joined(separator: "; ")))."
            }
            if !parseErrors.isEmpty {
                throw ModuleManagerError.commandFailed(
                    "Failed to register gemini-web-mcp due to invalid client config JSON: \(parseErrors.joined(separator: "; "))"
                )
            }
            return "gemini-web-mcp is already registered in all \(alreadyRegistered) detected MCP client(s)."

        case .uninstall:
            if clients.isEmpty {
                return "No supported MCP client config files detected."
            }
            var removed = 0
            var parseErrors: [String] = []
            for client in clients {
                let url = URL(fileURLWithPath: client.configPath)
                guard let data = try? Data(contentsOf: url) else {
                    parseErrors.append("\(client.name): unable to read \(url.lastPathComponent)")
                    continue
                }
                guard var root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
                    parseErrors.append("\(client.name): invalid JSON object in \(url.lastPathComponent)")
                    continue
                }
                guard var servers = root["mcpServers"] as? [String: Any] else { continue }
                let matchingKeys = servers.compactMap { key, value in
                    Self.isGeminiWebMCPEntry(key: key, value: value) ? key : nil
                }
                guard !matchingKeys.isEmpty else { continue }
                let backup = url.appendingPathExtension("bak")
                if !FileManager.default.fileExists(atPath: backup.path) {
                    try data.write(to: backup, options: [.atomic])
                }
                for k in matchingKeys {
                    servers.removeValue(forKey: k)
                }
                root["mcpServers"] = servers
                let out = try JSONSerialization.data(withJSONObject: root, options: [.prettyPrinted, .sortedKeys])
                try out.write(to: url, options: [.atomic])
                removed += 1
            }
            if removed > 0 {
                if parseErrors.isEmpty {
                    return "Unregistered gemini-web-mcp from \(removed) MCP client(s)."
                }
                return "Unregistered gemini-web-mcp from \(removed) MCP client(s); skipped \(parseErrors.count) with JSON errors (\(parseErrors.joined(separator: "; ")))."
            }
            if !parseErrors.isEmpty {
                throw ModuleManagerError.commandFailed(
                    "Failed to inspect MCP client config JSON: \(parseErrors.joined(separator: "; "))"
                )
            }
            return "No gemini-web-mcp entries found in detected MCP clients."

        case .start, .stop, .restart:
            return "MCP Server runs on-demand over stdio when invoked by your AI client."
        }
    }

    private func readBinaryVersion(_ bin: URL, kind: ModuleKind) async -> String? {
        guard kind == .approve || kind == .api else { return nil }
        let out = await runCommand(bin.path, ["--version"])
        guard out.exitCode == 0 else { return nil }
        let text = out.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? nil : text.components(separatedBy: .whitespaces).last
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
        return "Installed/upgraded \(kind.displayName) CLI into ~/.local/bin."
    }

    public static func parseLaunchctlProgram(_ output: String) -> String? {
        for line in output.split(whereSeparator: \.isNewline) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("program = ") {
                let raw = trimmed.dropFirst("program = ".count).trimmingCharacters(in: .whitespaces)
                if !raw.isEmpty {
                    return raw
                }
            }
        }
        return nil
    }

    public static func parseLaunchctlPrint(_ output: String) -> (running: Bool, pid: Int?) {
        var running = false
        var pid: Int?
        for line in output.split(whereSeparator: \.isNewline) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed == "state = running" || trimmed == "job state = running" {
                running = true
            } else if trimmed.hasPrefix("pid = ") {
                let raw = trimmed.dropFirst("pid = ".count).trimmingCharacters(in: .whitespaces)
                if let val = Int(raw), val > 0 {
                    pid = val
                }
            }
        }
        return (running, pid)
    }
}
