import Foundation
import Testing
@testable import GeminiWebCoreKit

struct ApproverHostServiceTests {
    @Test
    func parseAndForwardArgumentsAcrossSubcommandsAndFlags() {
        let home = URL(fileURLWithPath: "/tmp/test-home")
        let defaultCfg = "/tmp/test-home/.config/gemini-auto-approver/config.json"

        let def = ApproverHostService.parseArguments(["GeminiWebStudio", "--run-approver"], homeDirectory: home)
        #expect(def.configPath == defaultCfg && def.extraArgs.isEmpty)
        let custom = ApproverHostService.parseArguments(["GeminiWebStudio", "--run-approver", "--config", "/tmp/alt.json", "--verbose"], homeDirectory: home)
        #expect(custom.configPath == "/tmp/alt.json" && custom.extraArgs == ["--verbose"])

        let cases: [([String], Bool, [String])] = [
            (["GeminiWebStudio", "--run-approver"], true, ["watch", "--config", defaultCfg]),
            (["GeminiWebStudio", "--run-approver", "doctor", "--json"], true, ["doctor", "--config", defaultCfg, "--json"]),
            (["GeminiWebStudio", "--run-approver", "doctor"], false, ["doctor"]),
            (["GeminiWebStudio", "--run-approver", "once", "--dry-run"], true, ["once", "--config", defaultCfg, "--dry-run"]),
            (["GeminiWebStudio", "--run-approver", "watch", "--config", "/tmp/alt.json", "--interval", "2"], true, ["watch", "--config", "/tmp/alt.json", "--interval", "2"]),
            (["GeminiWebStudio", "--run-approver", "doctor", "--no-config"], true, ["doctor", "--no-config"]),
            (["GeminiWebStudio", "--run-approver", "--version"], true, ["--version"]),
        ]
        for (args, exists, expected) in cases {
            #expect(ApproverHostService.buildForwardedArguments(args, homeDirectory: home, fileExists: { _ in exists }) == expected)
        }
    }

    @Test
    func studioHostPlistFallbackLiveDriftReloadAndCookieRefreshPlist() async throws {
        let dir = try TestHelpers.makeTempDir("approver-host")
        defer { try? FileManager.default.removeItem(at: dir) }
        let home = dir.appendingPathComponent("home")
        let studioExec = try TestHelpers.makeExecutable(at: dir.appendingPathComponent("GeminiWebStudio"))

        // Fallback when studioExecutableURL == nil
        let fallbackMgr = ModuleManager(homeDirectory: home, launchAgentsDirectory: home.appendingPathComponent("Library/LaunchAgents"), binDirectory: home.appendingPathComponent(".local/bin"), studioExecutableURL: nil) { _, _ in CommandOutput(exitCode: 0, stdout: "", stderr: "") }
        try fallbackMgr.writeLaunchAgentPlist(for: .approve, to: try #require(fallbackMgr.plistURL(for: .approve)))
        #expect(!fallbackMgr.isApproverUsingStudioHost())

        // Studio host plist + live drift detection + bootout/bootstrap reload
        let mock = LockedBox<(liveProg: String, calls: [[String]])>(("/usr/local/bin/gemini-auto-approve", []))
        let mgr = ModuleManager(homeDirectory: home, launchAgentsDirectory: home.appendingPathComponent("Library/LaunchAgents"), binDirectory: home.appendingPathComponent(".local/bin"), studioExecutableURL: studioExec, uid: 501, retryBackoffMilliseconds: 0) { _, args in
            let prog = mock.withLock { $0.calls.append(args); return $0.liveProg }
            if args.first == "print" { return CommandOutput(exitCode: 0, stdout: "state = running\npid = 26610\nprogram = \(prog)\n", stderr: "") }
            return CommandOutput(exitCode: 0, stdout: "", stderr: "")
        }
        let plistURL = try #require(mgr.plistURL(for: .approve))
        try mgr.writeLaunchAgentPlist(for: .approve, to: plistURL)
        #expect(mgr.isApproverUsingStudioHost())
        #expect((try TestHelpers.readPlist(at: plistURL)["ProgramArguments"] as? [String]) == [studioExec.path, "--run-approver", "--config", home.appendingPathComponent(".config/gemini-auto-approver/config.json").path])
        #expect(await mgr.isApproverUsingStudioHostLive() == false)

        let msg = try await mgr.perform(.approve, action: .restart)
        #expect(msg.contains("reloaded"))
        let calls = mock.current.calls
        #expect(calls.contains(["bootout", "gui/501/com.gemini-auto-approver.watch"]) && calls.contains(["bootstrap", "gui/501", plistURL.path]))
        #expect(!calls.contains(["kickstart", "-k", "gui/501/com.gemini-auto-approver.watch"]))
        mock.withLock { $0.liveProg = studioExec.path }
        #expect(await mgr.isApproverUsingStudioHostLive())

        // Cookie refresh plist + headless log redaction
        try mgr.writeCookieRefreshLaunchAgentPlist()
        let cDict = try TestHelpers.readPlist(at: mgr.cookieRefreshPlistURL())
        let expectedLog = home.appendingPathComponent(".local/state/crouter/logs/gemini-cookie-refresh.log").path
        #expect(cDict["Label"] as? String == "com.gemini-web-mcp.cookie-refresh" && cDict["ProgramArguments"] as? [String] == [studioExec.path, "--once"] && cDict["StandardOutPath"] as? String == expectedLog)
        let okLine = CookieRefreshService.formatHeadlessLogLine(for: CookieRefreshStatus(checkedAt: "2026-12-19T11:20:00Z", mode: "once", ok: true, pid: 42, verified: true, error: nil))
        #expect(okLine == "[2026-12-19T11:20:00Z] cookie-refresh mode=once ok=true verified=true pid=42")
        let secLine = CookieRefreshService.formatHeadlessLogLine(for: CookieRefreshStatus(checkedAt: "2026-12-19T11:20:00Z", mode: "once", ok: false, pid: 42, verified: false, error: "__Secure-1PSID=SECRET_VALUE"))
        #expect(!secLine.contains("SECRET_VALUE") && secLine.contains("redacted"))
    }

    @Test
    func launchAtLoginServiceAndRunApproverHostSync() throws {
        let dir = try TestHelpers.makeTempDir("launch-login")
        defer { try? FileManager.default.removeItem(at: dir) }

        // Non-app-bundle guard
        let guarded = LaunchAtLoginService(isAppBundleProvider: { false }, statusProvider: { .enabled }, registerAction: { Issue.record("Should not register") }, unregisterAction: { Issue.record("Should not unregister") })
        #expect(!guarded.isEnabled())
        try guarded.setEnabled(true)
        #expect(!guarded.isEnabled())

        // LaunchAgent plist lifecycle
        let agentsDir = dir.appendingPathComponent("LaunchAgents")
        let appURL = dir.appendingPathComponent("Gemini Web Studio.app")
        let calls = LockedBox<[[String]]>([])
        let svc = LaunchAtLoginService(launchAgentsDirectory: agentsDir, appBundleURL: appURL, uid: 502, isAppBundleProvider: { true }, runLaunchctl: { args in calls.withLock { $0.append(args) }; return 0 })
        let plistURL = agentsDir.appendingPathComponent("com.gemini-web-mcp.studio.plist")
        #expect(!svc.isEnabled())
        try svc.setEnabled(true)
        #expect(svc.isEnabled())
        let dict = try TestHelpers.readPlist(at: plistURL)
        #expect(dict["ProgramArguments"] as? [String] == ["/usr/bin/open", "-g", appURL.path] && dict["RunAtLoad"] as? Bool == true && dict["KeepAlive"] as? Bool == false)
        try svc.setEnabled(false)
        #expect(!svc.isEnabled() && !FileManager.default.fileExists(atPath: plistURL.path) && calls.current.contains(["bootout", "gui/502/com.gemini-web-mcp.studio"]))

        // runApproverHostSync exit codes
        let emptyHome = dir.appendingPathComponent("empty")
        try FileManager.default.createDirectory(at: emptyHome, withIntermediateDirectories: true)
        #expect(ApproverHostService.runApproverHostSync(arguments: ["GeminiWebStudio", "--run-approver", "doctor"], homeDirectory: emptyHome, environment: ["PATH": "/nonexistent"]) == 127)

        let failHome = dir.appendingPathComponent("fail")
        try TestHelpers.makeExecutable(at: failHome.appendingPathComponent(".local/bin/gemini-auto-approve"), body: "#!/bin/sh\nexit 23\n")
        #expect(ApproverHostService.runApproverHostSync(arguments: ["GeminiWebStudio", "--run-approver", "once"], homeDirectory: failHome) == 23)
    }
}
