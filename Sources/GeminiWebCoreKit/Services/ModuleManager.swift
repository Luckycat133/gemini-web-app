import Foundation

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
    public let uid: UInt32
    private let runCommand: CommandRunner

    public init(
        homeDirectory: URL? = nil,
        launchAgentsDirectory: URL? = nil,
        binDirectory: URL? = nil,
        uid: UInt32 = getuid(),
        runCommand: CommandRunner? = nil
    ) {
        let home = homeDirectory ?? FileManager.default.homeDirectoryForCurrentUser
        self.homeDirectory = home
        self.launchAgentsDirectory = launchAgentsDirectory ?? home.appendingPathComponent("Library/LaunchAgents")
        self.binDirectory = binDirectory ?? home.appendingPathComponent(".local/bin")
        self.uid = uid
        self.runCommand = runCommand ?? Self.defaultRunner
    }

    public static let defaultRunner: CommandRunner = { executable, arguments in
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let proc = Process()
                proc.executableURL = URL(fileURLWithPath: executable)
                proc.arguments = arguments
                proc.standardInput = FileHandle.nullDevice
                let outPipe = Pipe()
                let errPipe = Pipe()
                proc.standardOutput = outPipe
                proc.standardError = errPipe

                do {
                    try proc.run()
                } catch {
                    continuation.resume(returning: CommandOutput(exitCode: -1, stdout: "", stderr: error.localizedDescription))
                    return
                }

                let timeoutWork = DispatchWorkItem {
                    if proc.isRunning {
                        proc.terminate()
                    }
                }
                DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 30, execute: timeoutWork)

                final class DataBox: @unchecked Sendable {
                    var data = Data()
                }
                let outBox = DataBox()
                let errBox = DataBox()
                let group = DispatchGroup()

                group.enter()
                DispatchQueue.global(qos: .userInitiated).async {
                    outBox.data = (try? outPipe.fileHandleForReading.readToEnd()) ?? Data()
                    group.leave()
                }
                group.enter()
                DispatchQueue.global(qos: .userInitiated).async {
                    errBox.data = (try? errPipe.fileHandleForReading.readToEnd()) ?? Data()
                    group.leave()
                }

                group.wait()
                proc.waitUntilExit()
                timeoutWork.cancel()

                let out = String(decoding: outBox.data, as: UTF8.self)
                let err = String(decoding: errBox.data, as: UTF8.self)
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

    public func plistURL(for kind: ModuleKind) -> URL? {
        guard let label = kind.launchAgentLabel else { return nil }
        return launchAgentsDirectory.appendingPathComponent("\(label).plist")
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
            var boot = await runCommand("/bin/launchctl", ["bootstrap", "gui/\(uid)", plist.path])
            if boot.exitCode != 0 {
                try? await Task.sleep(for: .milliseconds(300))
                boot = await runCommand("/bin/launchctl", ["bootstrap", "gui/\(uid)", plist.path])
            }
            if boot.exitCode != 0 {
                throw ModuleManagerError.commandFailed("launchctl bootstrap failed: \(boot.stderr.trimmingCharacters(in: .whitespacesAndNewlines))")
            }
            if kind == .approve {
                await reconcileGatewayApprovalFlag()
            }
            return "\(kind.displayName) installed and started."

        case .uninstall:
            _ = await runCommand("/bin/launchctl", ["bootout", domainTarget])
            if FileManager.default.fileExists(atPath: plist.path) {
                try FileManager.default.removeItem(at: plist)
            }
            if kind == .approve {
                await reconcileGatewayApprovalFlag()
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

    public func writeLaunchAgentPlist(for kind: ModuleKind, to url: URL) throws {
        let dir = url.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

        let pathEnv = "\(binDirectory.path):/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
        let logsDir = homeDirectory.appendingPathComponent(".local/state/crouter/logs")
        try FileManager.default.createDirectory(at: logsDir, withIntermediateDirectories: true)

        var existingEnv: [String: String] = [:]
        if let existingData = try? Data(contentsOf: url) {
            let backup = url.appendingPathExtension("bak")
            if !FileManager.default.fileExists(atPath: backup.path) {
                try existingData.write(to: backup, options: [.atomic])
            }
            if let existingPlist = try? PropertyListSerialization.propertyList(from: existingData, format: nil) as? [String: Any],
               let env = existingPlist["EnvironmentVariables"] as? [String: String] {
                existingEnv = env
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
            dict = [
                "Label": kind.launchAgentLabel!,
                "ProgramArguments": [
                    binaryURL(for: .api).path,
                    "--host", "127.0.0.1",
                    "--port", "18090",
                    "--log-level", "warning",
                ],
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
            dict = [
                "Label": kind.launchAgentLabel!,
                "ProgramArguments": [
                    binaryURL(for: .approve).path,
                    "watch",
                    "--config", cfgPath,
                ],
                "EnvironmentVariables": env,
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

    private func reconcileGatewayApprovalFlag() async {
        guard let apiPlist = plistURL(for: .api),
              FileManager.default.fileExists(atPath: apiPlist.path),
              FileManager.default.isExecutableFile(atPath: binaryURL(for: .api).path)
        else { return }
        let apiStatus = await status(for: .api)
        try? writeLaunchAgentPlist(for: .api, to: apiPlist)
        if apiStatus.state == .running, let apiLabel = ModuleKind.api.launchAgentLabel {
            let target = "gui/\(uid)/\(apiLabel)"
            _ = await runCommand("/bin/launchctl", ["bootout", target])
            _ = await runCommand("/bin/launchctl", ["bootstrap", "gui/\(uid)", apiPlist.path])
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
                registered = servers.keys.contains(where: Self.isGeminiMCPKey)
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

    private static func isGeminiMCPKey(_ key: String) -> Bool {
        let low = key.lowercased()
        return low.contains("gemini-web") || low == "gemini"
    }

    private func performMCPAction(_ action: ModuleAction) throws -> String {
        let bin = binaryURL(for: .mcp)
        let clients = detectMCPClients().filter(\.detected)
        switch action {
        case .install:
            guard FileManager.default.isExecutableFile(atPath: bin.path) else {
                throw ModuleManagerError.binaryNotFound(.mcp, bin.path)
            }
            var updated = 0
            for client in clients where !client.registered {
                let url = URL(fileURLWithPath: client.configPath)
                guard let data = try? Data(contentsOf: url),
                      var root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
                else { continue }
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
            return updated > 0
                ? "Registered gemini-web-mcp in \(updated) MCP client(s)."
                : "gemini-web-mcp is already registered in all detected MCP clients."

        case .uninstall:
            var removed = 0
            for client in clients where client.registered {
                let url = URL(fileURLWithPath: client.configPath)
                guard let data = try? Data(contentsOf: url),
                      var root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
                      var servers = root["mcpServers"] as? [String: Any]
                else { continue }
                let matchingKeys = servers.keys.filter(Self.isGeminiMCPKey)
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
            return removed > 0
                ? "Unregistered gemini-web-mcp from \(removed) MCP client(s)."
                : "No gemini-web-mcp entries found in detected MCP clients."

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
