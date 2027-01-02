import Foundation
import Testing
@testable import GeminiWebCoreKit

struct ModuleManagerTests {
    private func makeEnv() throws -> (home: URL, agents: URL, bin: URL) {
        let home = try TestHelpers.makeTempDir("module-mgr")
        let agents = home.appendingPathComponent("Library/LaunchAgents", isDirectory: true)
        let bin = home.appendingPathComponent(".local/bin", isDirectory: true)
        try FileManager.default.createDirectory(at: agents, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: bin, withIntermediateDirectories: true)
        return (home, agents, bin)
    }

    @Test
    func parseLaunchctlPrintAndAPIPlistApprovalCoordination() throws {
        let running = ModuleManager.parseLaunchctlPrint("gui/501/com.gemini-web-mcp.gateway = {\n state = running\n pid = 42421\n}")
        #expect(running.running && running.pid == 42421)
        let stopped = ModuleManager.parseLaunchctlPrint("state = not running\n")
        #expect(!stopped.running && stopped.pid == nil)

        let env = try makeEnv()
        defer { try? FileManager.default.removeItem(at: env.home) }
        try TestHelpers.makeExecutable(at: env.bin.appendingPathComponent("gemini-web-gateway"))
        let mgr = ModuleManager(homeDirectory: env.home, launchAgentsDirectory: env.agents, binDirectory: env.bin, uid: 501)
        let apiPlist = try #require(mgr.plistURL(for: .api))
        let approvePlist = try #require(mgr.plistURL(for: .approve))

        try mgr.writeLaunchAgentPlist(for: .api, to: apiPlist)
        var plist = try TestHelpers.readPlist(at: apiPlist)
        var pEnv = try #require(plist["EnvironmentVariables"] as? [String: String])
        #expect(pEnv["GEMINI_TASK_MAC_APP_APPROVALS"] == "true" && pEnv["GEMINI_API_UPSTREAM_TIMEOUT"] == "0")

        // Preserves custom timeout on rewrite
        pEnv["GEMINI_API_UPSTREAM_TIMEOUT"] = "45"
        plist["EnvironmentVariables"] = pEnv
        try TestHelpers.writePlist(plist, to: apiPlist)
        try mgr.writeLaunchAgentPlist(for: .api, to: apiPlist)
        #expect((try TestHelpers.readPlist(at: apiPlist)["EnvironmentVariables"] as? [String: String])?["GEMINI_API_UPSTREAM_TIMEOUT"] == "45")

        // Approver presence disables built-in gateway mac approvals
        try mgr.writeLaunchAgentPlist(for: .approve, to: approvePlist)
        try mgr.writeLaunchAgentPlist(for: .api, to: apiPlist)
        #expect((try TestHelpers.readPlist(at: apiPlist)["EnvironmentVariables"] as? [String: String])?["GEMINI_TASK_MAC_APP_APPROVALS"] == "false")
    }

    @Test
    func serviceLifecycleReconcileRetryAndCustomBinaryPreservation() async throws {
        let env = try makeEnv()
        defer { try? FileManager.default.removeItem(at: env.home) }
        try TestHelpers.makeExecutable(at: env.bin.appendingPathComponent("gemini-web-gateway"))
        try TestHelpers.makeExecutable(at: env.bin.appendingPathComponent("gemini-auto-approve"))

        let calls = LockedBox<[(String, [String])]>([])
        let bootAttempts = LockedBox(0)
        let mgr = ModuleManager(homeDirectory: env.home, launchAgentsDirectory: env.agents, binDirectory: env.bin, uid: 501, retryBackoffMilliseconds: 1) { exe, args in
            calls.withLock { $0.append((exe, args)) }
            if args.first == "print" { return CommandOutput(exitCode: 0, stdout: "state = running\npid = 9999\n", stderr: "") }
            if args.first == "--version" { return CommandOutput(exitCode: 0, stdout: "gemini-web-gateway 0.1.9\n", stderr: "") }
            if args.first == "bootstrap", args.last?.hasSuffix("com.gemini-web-mcp.gateway.plist") == true {
                if bootAttempts.withLock({ $0 += 1; return $0 }) < 3 { return CommandOutput(exitCode: 5, stdout: "", stderr: "I/O error") }
            }
            return CommandOutput(exitCode: 0, stdout: "", stderr: "")
        }

        // Custom API plist with secret key + custom ProgramArguments reconciled across approver install/uninstall
        let apiPlist = try #require(mgr.plistURL(for: .api))
        let customArgs = [env.home.appendingPathComponent("custom-gw").path, "--host", "0.0.0.0", "--port", "19090"]
        try TestHelpers.writePlist([
            "Label": "com.gemini-web-mcp.gateway", "ProgramArguments": customArgs,
            "EnvironmentVariables": ["GEMINI_GATEWAY_API_KEY": "secret-custom-key", "GEMINI_TASK_MAC_APP_APPROVALS": "true"],
        ], to: apiPlist)

        _ = try await mgr.perform(.approve, action: .install)
        #expect(bootAttempts.current == 3)
        let approveDict = try TestHelpers.readPlist(at: try #require(mgr.plistURL(for: .approve)))
        #expect(approveDict["LimitLoadToSessionType"] as? String == "Aqua" && approveDict["ProcessType"] as? String == "Interactive")
        let afterApprove = try TestHelpers.readPlist(at: apiPlist)
        #expect(afterApprove["ProgramArguments"] as? [String] == customArgs)
        #expect((afterApprove["EnvironmentVariables"] as? [String: String])?["GEMINI_TASK_MAC_APP_APPROVALS"] == "false")
        #expect((afterApprove["EnvironmentVariables"] as? [String: String])?["GEMINI_GATEWAY_API_KEY"] == "secret-custom-key")

        _ = try await mgr.perform(.approve, action: .uninstall)
        #expect((try TestHelpers.readPlist(at: apiPlist)["EnvironmentVariables"] as? [String: String])?["GEMINI_TASK_MAC_APP_APPROVALS"] == "true")

        // Full API install -> status -> restart -> stop -> uninstall
        let msg = try await mgr.perform(.api, action: .install)
        #expect(msg.contains("installed and started"))
        let status = await mgr.status(for: .api)
        #expect(status.state == .running && status.pid == 9999 && status.version == "0.1.9")
        _ = try await mgr.perform(.api, action: .restart)
        _ = try await mgr.perform(.api, action: .stop)
        _ = try await mgr.perform(.api, action: .uninstall)
        #expect(!FileManager.default.fileExists(atPath: apiPlist.path))
        let snap = calls.current
        #expect(snap.contains { $0.0 == "/bin/launchctl" && $0.1 == ["kickstart", "-k", "gui/501/com.gemini-web-mcp.gateway"] })
        #expect(snap.contains { $0.0 == "/bin/launchctl" && $0.1 == ["bootout", "gui/501/com.gemini-web-mcp.gateway"] })
    }

    @Test
    func mcpRegistrationBackupsUnrelatedServersAndAntigravitySymlink() async throws {
        let env = try makeEnv()
        defer { try? FileManager.default.removeItem(at: env.home) }
        try TestHelpers.makeExecutable(at: env.bin.appendingPathComponent("gemini-web-mcp"))
        let mgr = ModuleManager(homeDirectory: env.home, launchAgentsDirectory: env.agents, binDirectory: env.bin, uid: 501)

        // Zero clients -> error; invalid JSON -> error
        #expect(throws: ModuleManagerError.self) { _ = try mgr.performMCPAction(.install) }
        let claude = env.home.appendingPathComponent(".claude.json")
        try Data("{ invalid json".utf8).write(to: claude)
        #expect(throws: ModuleManagerError.self) { _ = try mgr.performMCPAction(.install) }

        // Preserves unrelated "gemini" and "gemini-web-search" servers & creates .bak
        try Data(#"{"mcpServers":{"other":{"command":"/bin/echo"},"gemini":{"command":"/usr/local/bin/google-gemini-api-mcp"},"gemini-web-search":{"command":"/usr/local/bin/gemini-web-search"}}}"#.utf8).write(to: claude)
        #expect(mgr.detectMCPClients().first(where: { $0.id == "claude-code" })?.registered == false)
        _ = try await mgr.perform(.mcp, action: .install)
        #expect(FileManager.default.fileExists(atPath: claude.appendingPathExtension("bak").path))
        #expect(mgr.detectMCPClients().first(where: { $0.id == "claude-code" })?.registered == true)
        _ = try await mgr.perform(.mcp, action: .uninstall)
        let servers = ((try JSONSerialization.jsonObject(with: Data(contentsOf: claude)) as? [String: Any])?["mcpServers"] as? [String: Any]) ?? [:]
        #expect(servers["gemini-web-mcp"] == nil && servers["other"] != nil && servers["gemini"] != nil && servers["gemini-web-search"] != nil)

        // Antigravity symlink preservation
        let realFile = env.home.appendingPathComponent("real/mcp_config.json")
        try FileManager.default.createDirectory(at: realFile.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(#"{"mcpServers":{}}"#.utf8).write(to: realFile)
        let linkURL = env.home.appendingPathComponent(".gemini/config/mcp_config.json")
        try FileManager.default.createDirectory(at: linkURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(at: linkURL, withDestinationURL: realFile)
        try mgr.registerMCPClient(id: "antigravity")
        #expect((try FileManager.default.attributesOfItem(atPath: linkURL.path)[.type] as? FileAttributeType) == .typeSymbolicLink)
        try mgr.unregisterMCPClient(id: "antigravity")
        #expect((try FileManager.default.attributesOfItem(atPath: linkURL.path)[.type] as? FileAttributeType) == .typeSymbolicLink)
    }

    @Test
    func cookieRefreshAgentMigrationAndSIGKILLEscalation() async throws {
        let env = try makeEnv()
        defer { try? FileManager.default.removeItem(at: env.home) }
        let studioExec = try TestHelpers.makeExecutable(at: env.home.appendingPathComponent("GeminiWebStudio"))
        let calls = LockedBox<[[String]]>([])
        let mgr = ModuleManager(homeDirectory: env.home, launchAgentsDirectory: env.agents, binDirectory: env.bin, studioExecutableURL: studioExec, uid: 501, retryBackoffMilliseconds: 1) { _, args in
            calls.withLock { $0.append(args) }
            if args.first == "print" { return CommandOutput(exitCode: 0, stdout: "state = not running\nprogram = \(studioExec.path)\n", stderr: "") }
            return CommandOutput(exitCode: 0, stdout: "", stderr: "")
        }

        let plistURL = mgr.cookieRefreshPlistURL()
        try TestHelpers.writePlist(["Label": ModuleManager.cookieRefreshLabel, "ProgramArguments": [studioExec.path, "--once"], "StartInterval": 2400, "KeepAlive": true], to: plistURL)
        #expect(await mgr.ensureCookieRefreshLaunchAgentInstalled())
        let migrated = try TestHelpers.readPlist(at: plistURL)
        #expect(migrated["StartInterval"] == nil && migrated["KeepAlive"] as? Bool == false && migrated["RunAtLoad"] as? Bool == false)
        #expect(calls.current.contains(["bootstrap", "gui/501", plistURL.path]))

        let start = Date()
        let out = await ModuleManager.runProcess(executable: "/usr/bin/python3", arguments: ["-c", "import signal, time; signal.signal(signal.SIGTERM, signal.SIG_IGN); time.sleep(10)"], timeoutSeconds: 0.2, killGraceSeconds: 0.2)
        #expect(out.exitCode != 0 && Date().timeIntervalSince(start) < 3.0)
    }
}
