import Foundation

extension ModuleManager {
    public static let cookieRefreshLabel = "com.gemini-web-mcp.cookie-refresh"

    public func cookieRefreshPlistURL() -> URL {
        launchAgentsDirectory.appendingPathComponent("\(Self.cookieRefreshLabel).plist")
    }

    public func cookieRefreshLogURL() -> URL {
        homeDirectory.appendingPathComponent(".local/state/crouter/logs/gemini-cookie-refresh.log")
    }

    private func writePrivatePlist(_ dict: [String: Any], to url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try SecureFileIO.writeAtomicPrivateFile(try PropertyListSerialization.data(fromPropertyList: dict, format: .xml, options: 0), to: url)
    }

    private func readPlistDict(at url: URL) -> [String: Any]? {
        guard FileManager.default.fileExists(atPath: url.path),
              let data = try? SecureFileIO.readRegularFileNoFollow(url),
              let dict = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]
        else { return nil }
        return dict
    }

    public func writeCookieRefreshLaunchAgentPlist(to url: URL? = nil) throws {
        guard let studioExec = studioExecutableURL else {
            throw ModuleManagerError.commandFailed("Gemini Web Studio executable not found for cookie-refresh LaunchAgent.")
        }
        let logURL = cookieRefreshLogURL()
        try FileManager.default.createDirectory(at: logURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try writePrivatePlist([
            "Label": Self.cookieRefreshLabel,
            "ProgramArguments": [studioExec.path, "--once"],
            "EnvironmentVariables": ["HOME": homeDirectory.path, "PATH": launchAgentPathEnv()],
            "LimitLoadToSessionType": "Aqua", "ProcessType": "Background",
            "RunAtLoad": false, "KeepAlive": false,
            "StandardOutPath": logURL.path, "StandardErrorPath": logURL.path,
        ], to: url ?? cookieRefreshPlistURL())
    }

    @discardableResult
    public func ensureCookieRefreshLaunchAgentInstalled() async -> Bool {
        guard let studioExec = studioExecutableURL, FileManager.default.isExecutableFile(atPath: studioExec.path) else { return false }
        let plistURL = cookieRefreshPlistURL()
        let domainTarget = "gui/\(uid)/\(Self.cookieRefreshLabel)"
        if let snap = await probeLaunchAgent(domainTarget: domainTarget), snap.program == studioExec.path,
           let existing = readPlistDict(at: plistURL),
           (existing["ProgramArguments"] as? [String]) == [studioExec.path, "--once"],
           existing["StartInterval"] == nil, (existing["KeepAlive"] as? Bool) != true {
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

    func launchAgentDomainTarget(for kind: ModuleKind) -> String? { kind.launchAgentLabel.map { "gui/\(uid)/\($0)" } }
    func launchAgentPathEnv() -> String { "\(binDirectory.path):/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin" }

    struct LaunchctlJobSnapshot { let running: Bool; let pid: Int?; let program: String? }

    func probeLaunchAgent(domainTarget: String) async -> LaunchctlJobSnapshot? {
        let probe = await runCommand("/bin/launchctl", ["print", domainTarget])
        guard probe.exitCode == 0 else { return nil }
        let parsed = Self.parseLaunchctlPrint(probe.stdout)
        return LaunchctlJobSnapshot(running: parsed.running, pid: parsed.pid, program: Self.parseLaunchctlProgram(probe.stdout))
    }

    func isApproverPlistInstalled() -> Bool { plistURL(for: .approve).map { FileManager.default.fileExists(atPath: $0.path) } ?? false }
    public func isApproverUsingStudioHost() -> Bool { plistProgramArguments(for: .approve)?.contains("--run-approver") ?? false }

    public func isApproverUsingStudioHostLive() async -> Bool {
        guard isApproverUsingStudioHost(),
              let expectedProgram = plistProgramArguments(for: .approve)?.first,
              let domainTarget = launchAgentDomainTarget(for: .approve),
              let liveProgram = await probeLaunchAgent(domainTarget: domainTarget)?.program else { return false }
        return liveProgram == expectedProgram
    }

    func plistProgramArguments(for kind: ModuleKind) -> [String]? {
        guard let plist = plistURL(for: kind), let args = readPlistDict(at: plist)?["ProgramArguments"] as? [String], !args.isEmpty else { return nil }
        return args
    }

    public func reloadLaunchAgent(for kind: ModuleKind) async throws -> String {
        guard let label = kind.launchAgentLabel, let plist = plistURL(for: kind) else {
            throw ModuleManagerError.commandFailed("Unsupported service module: \(kind.rawValue)")
        }
        guard FileManager.default.fileExists(atPath: plist.path) else {
            throw ModuleManagerError.commandFailed("\(kind.displayName) is not installed.")
        }
        _ = await runCommand("/bin/launchctl", ["bootout", "gui/\(uid)/\(label)"])
        try await bootstrapWithRetry(plistPath: plist.path)
        return "\(kind.displayName) reloaded."
    }

    public func writeLaunchAgentPlist(for kind: ModuleKind, to url: URL) throws {
        guard kind != .mcp, let label = kind.launchAgentLabel else { return }
        let logsDir = homeDirectory.appendingPathComponent(".local/state/crouter/logs")
        try FileManager.default.createDirectory(at: logsDir, withIntermediateDirectories: true)

        var existingDict: [String: Any]?
        var env: [String: String] = [:]
        if FileManager.default.fileExists(atPath: url.path) {
            let existingData = try SecureFileIO.readRegularFileNoFollow(url)
            let backup = url.appendingPathExtension("bak")
            if !FileManager.default.fileExists(atPath: backup.path) { try SecureFileIO.writeAtomicPrivateFile(existingData, to: backup) }
            if let plist = try PropertyListSerialization.propertyList(from: existingData, format: nil) as? [String: Any] {
                existingDict = plist
                env = (plist["EnvironmentVariables"] as? [String: String]) ?? [:]
            }
        }
        env["HOME"] = homeDirectory.path
        env["PATH"] = launchAgentPathEnv()
        env["PYTHONUNBUFFERED"] = "1"

        let logFile: String
        let programArgs: [String]
        if kind == .api {
            logFile = logsDir.appendingPathComponent("gemini-web-api.log").path
            let defaults: [String: String] = [
                "GEMINI_AUTO_REFRESH": "true", "GEMINI_BROWSER_AUTO_LOAD": "true",
                "GEMINI_CHAT_RETENTION_SECONDS": "0", "GEMINI_API_UPSTREAM_TIMEOUT": "0",
                "GEMINI_TASK_PREFER_CONVERSATION_ALLOW": "true",
                "GEMINI_COOKIE_PATH": homeDirectory.appendingPathComponent(".local/state/gemini-web-mcp/cookies").path,
                "GEMINI_OPERATION_DB_PATH": homeDirectory.appendingPathComponent(".local/state/gemini-web-mcp/dsh/operations.sqlite3").path,
                "GEMINI_CLEANUP_DB_PATH": homeDirectory.appendingPathComponent(".local/state/gemini-web-mcp/dsh/cleanup.sqlite3").path,
            ]
            for (k, v) in defaults where env[k] == nil { env[k] = v }
            env["GEMINI_TASK_MAC_APP_APPROVALS"] = isApproverPlistInstalled() ? "false" : "true"
            programArgs = (existingDict?["ProgramArguments"] as? [String]).flatMap { $0.isEmpty ? nil : $0 }
                ?? [binaryURL(for: .api).path, "--host", "127.0.0.1", "--port", "18090", "--log-level", "warning"]
        } else {
            logFile = logsDir.appendingPathComponent("gemini-auto-approver.log").path
            let cfgPath = homeDirectory.appendingPathComponent(".config/gemini-auto-approver/config.json").path
            programArgs = studioExecutableURL.map { [$0.path, "--run-approver", "--config", cfgPath] }
                ?? [binaryURL(for: .approve).path, "watch", "--config", cfgPath]
        }

        try writePrivatePlist([
            "Label": label, "ProgramArguments": programArgs, "EnvironmentVariables": env,
            "LimitLoadToSessionType": "Aqua", "ProcessType": "Interactive",
            "RunAtLoad": true, "KeepAlive": true, "ThrottleInterval": 5,
            "StandardOutPath": logFile, "StandardErrorPath": logFile,
        ], to: url)
    }

    func bootstrapWithRetry(plistPath: String, maxRetries: Int = 5) async throws {
        let retries = max(0, maxRetries)
        var last = CommandOutput(exitCode: -1, stdout: "", stderr: "")
        for attempt in 0...retries {
            let boot = await runCommand("/bin/launchctl", ["bootstrap", "gui/\(uid)", plistPath])
            if boot.exitCode == 0 { return }
            last = boot
            if attempt < retries && retryBackoffMilliseconds > 0 { try? await Task.sleep(for: .milliseconds(retryBackoffMilliseconds)) }
        }
        let err = last.stderr.trimmingCharacters(in: .whitespacesAndNewlines)
        let out = last.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
        throw ModuleManagerError.commandFailed("launchctl bootstrap failed: \(!err.isEmpty ? err : (!out.isEmpty ? out : "exit \(last.exitCode)"))")
    }

    func reconcileGatewayApprovalFlag() async throws {
        guard let apiPlist = plistURL(for: .api), FileManager.default.fileExists(atPath: apiPlist.path) else { return }
        let apiStatus = await status(for: .api)
        let existingData = try SecureFileIO.readRegularFileNoFollow(apiPlist)
        guard var existingDict = try PropertyListSerialization.propertyList(from: existingData, format: nil) as? [String: Any] else {
            throw ModuleManagerError.commandFailed("Invalid plist dictionary in \(apiPlist.lastPathComponent)")
        }
        let backup = apiPlist.appendingPathExtension("bak")
        if !FileManager.default.fileExists(atPath: backup.path) { try SecureFileIO.writeAtomicPrivateFile(existingData, to: backup) }
        var env = (existingDict["EnvironmentVariables"] as? [String: String]) ?? [:]
        env["GEMINI_TASK_MAC_APP_APPROVALS"] = isApproverPlistInstalled() ? "false" : "true"
        existingDict["EnvironmentVariables"] = env
        try writePrivatePlist(existingDict, to: apiPlist)
        guard apiStatus.state == .running, let apiLabel = ModuleKind.api.launchAgentLabel else { return }
        _ = await runCommand("/bin/launchctl", ["bootout", "gui/\(uid)/\(apiLabel)"])
        do {
            try await bootstrapWithRetry(plistPath: apiPlist.path)
        } catch {
            if let backupData = try? SecureFileIO.readRegularFileNoFollow(backup) {
                try? SecureFileIO.writeAtomicPrivateFile(backupData, to: apiPlist)
                _ = await runCommand("/bin/launchctl", ["bootstrap", "gui/\(uid)", apiPlist.path])
            }
            throw error
        }
    }

    public static func parseLaunchctlProgram(_ output: String) -> String? {
        for line in output.split(whereSeparator: \.isNewline) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("program = ") {
                let raw = trimmed.dropFirst("program = ".count).trimmingCharacters(in: .whitespaces)
                if !raw.isEmpty { return raw }
            }
        }
        return nil
    }

    public static func parseLaunchctlPrint(_ output: String) -> (running: Bool, pid: Int?) {
        var running = false
        var pid: Int?
        for line in output.split(whereSeparator: \.isNewline) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed == "state = running" || trimmed == "job state = running" { running = true }
            else if trimmed.hasPrefix("pid = "), let val = Int(trimmed.dropFirst("pid = ".count).trimmingCharacters(in: .whitespaces)), val > 0 { pid = val }
        }
        return (running, pid)
    }
}
