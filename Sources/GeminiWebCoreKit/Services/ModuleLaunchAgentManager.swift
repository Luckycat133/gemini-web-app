import Foundation

/// LaunchAgent plist generation, launchd bootstrap/reload, and `launchctl print` parsing.
extension ModuleManager {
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
        let pathEnv = launchAgentPathEnv()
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
        try SecureFileIO.writeAtomicPrivateFile(data, to: targetURL)
    }

    /// Ensures the on-demand `com.gemini-web-mcp.cookie-refresh` LaunchAgent plist is written
    /// and bootstrapped into `gui/<uid>`, skipping cleanly if already loaded with matching `ProgramArguments`.
    @discardableResult
    public func ensureCookieRefreshLaunchAgentInstalled() async -> Bool {
        guard let studioExec = studioExecutableURL,
              FileManager.default.isExecutableFile(atPath: studioExec.path)
        else {
            return false
        }
        let plistURL = cookieRefreshPlistURL()
        let expectedArgs = [studioExec.path, "--once"]
        let domainTarget = "gui/\(uid)/\(Self.cookieRefreshLabel)"

        if let snapshot = await probeLaunchAgent(domainTarget: domainTarget),
           snapshot.program == studioExec.path,
           FileManager.default.fileExists(atPath: plistURL.path),
           let data = try? SecureFileIO.readRegularFileNoFollow(plistURL),
           let dict = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
           let existingArgs = dict["ProgramArguments"] as? [String],
           existingArgs == expectedArgs && dict["StartInterval"] == nil && (dict["KeepAlive"] as? Bool) != true {
            return true
        }

        do {
            try writeCookieRefreshLaunchAgentPlist(to: plistURL)
            _ = await runCommand("/bin/launchctl", ["bootout", domainTarget])
            try await bootstrapWithRetry(plistPath: plistURL.path)
            return true
        } catch {
            return false
        }
    }

    func launchAgentDomainTarget(for kind: ModuleKind) -> String? {
        guard let label = kind.launchAgentLabel else { return nil }
        return "gui/\(uid)/\(label)"
    }

    func launchAgentPathEnv() -> String {
        "\(binDirectory.path):/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
    }

    struct LaunchctlJobSnapshot {
        let running: Bool
        let pid: Int?
        let program: String?
    }

    func probeLaunchAgent(domainTarget: String) async -> LaunchctlJobSnapshot? {
        let probe = await runCommand("/bin/launchctl", ["print", domainTarget])
        guard probe.exitCode == 0 else { return nil }
        let parsed = Self.parseLaunchctlPrint(probe.stdout)
        let program = Self.parseLaunchctlProgram(probe.stdout)
        return LaunchctlJobSnapshot(running: parsed.running, pid: parsed.pid, program: program)
    }

    func isApproverPlistInstalled() -> Bool {
        plistURL(for: .approve).map { FileManager.default.fileExists(atPath: $0.path) } ?? false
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
              let domainTarget = launchAgentDomainTarget(for: .approve)
        else {
            return false
        }
        guard let snapshot = await probeLaunchAgent(domainTarget: domainTarget),
              let liveProgram = snapshot.program
        else {
            return false
        }
        return liveProgram == expectedProgram
    }

    func plistProgramArguments(for kind: ModuleKind) -> [String]? {
        guard let plist = plistURL(for: kind),
              FileManager.default.fileExists(atPath: plist.path)
        else { return nil }
        guard let data = try? SecureFileIO.readRegularFileNoFollow(plist),
              let rawObj = try? PropertyListSerialization.propertyList(from: data, format: nil),
              let dict = rawObj as? [String: Any],
              let args = dict["ProgramArguments"] as? [String],
              !args.isEmpty
        else {
            return nil
        }
        return args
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

        let pathEnv = launchAgentPathEnv()
        let logsDir = homeDirectory.appendingPathComponent(".local/state/crouter/logs")
        try FileManager.default.createDirectory(at: logsDir, withIntermediateDirectories: true)

        var existingPlistDict: [String: Any]?
        var existingEnv: [String: String] = [:]
        if FileManager.default.fileExists(atPath: url.path) {
            let existingData = try SecureFileIO.readRegularFileNoFollow(url)
            let backup = url.appendingPathExtension("bak")
            if !FileManager.default.fileExists(atPath: backup.path) {
                try SecureFileIO.writeAtomicPrivateFile(existingData, to: backup)
            }
            if let existingPlist = try PropertyListSerialization.propertyList(from: existingData, format: nil) as? [String: Any] {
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
            let approverInstalled = isApproverPlistInstalled()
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
        try SecureFileIO.writeAtomicPrivateFile(data, to: url)
    }

    func bootstrapWithRetry(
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

    func reconcileGatewayApprovalFlag() async throws {
        guard let apiPlist = plistURL(for: .api),
              FileManager.default.fileExists(atPath: apiPlist.path)
        else { return }
        let apiStatus = await status(for: .api)
        let approverInstalled = isApproverPlistInstalled()
        let existingData = try SecureFileIO.readRegularFileNoFollow(apiPlist)
        guard var existingDict = try PropertyListSerialization.propertyList(from: existingData, format: nil) as? [String: Any] else {
            throw ModuleManagerError.commandFailed("Invalid plist dictionary in \(apiPlist.lastPathComponent)")
        }
        let backup = apiPlist.appendingPathExtension("bak")
        if !FileManager.default.fileExists(atPath: backup.path) {
            try SecureFileIO.writeAtomicPrivateFile(existingData, to: backup)
        }
        var env = (existingDict["EnvironmentVariables"] as? [String: String]) ?? [:]
        env["GEMINI_TASK_MAC_APP_APPROVALS"] = approverInstalled ? "false" : "true"
        existingDict["EnvironmentVariables"] = env
        let updatedData = try PropertyListSerialization.data(fromPropertyList: existingDict, format: .xml, options: 0)
        try SecureFileIO.writeAtomicPrivateFile(updatedData, to: apiPlist)
        if apiStatus.state == .running, let apiLabel = ModuleKind.api.launchAgentLabel {
            let target = "gui/\(uid)/\(apiLabel)"
            _ = await runCommand("/bin/launchctl", ["bootout", target])
            do {
                try await bootstrapWithRetry(plistPath: apiPlist.path)
            } catch {
                if FileManager.default.fileExists(atPath: backup.path),
                   let backupData = try? SecureFileIO.readRegularFileNoFollow(backup) {
                    try? SecureFileIO.writeAtomicPrivateFile(backupData, to: apiPlist)
                    _ = await runCommand("/bin/launchctl", ["bootstrap", "gui/\(uid)", apiPlist.path])
                }
                throw error
            }
        }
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
