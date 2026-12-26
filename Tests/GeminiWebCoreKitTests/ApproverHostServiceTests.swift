import Foundation
import Testing
@testable import GeminiWebCoreKit

struct ApproverHostServiceTests {
    @Test
    func parseArgumentsUsesDefaultsAndExtractsConfig() {
        let home = URL(fileURLWithPath: "/tmp/test-home")
        let defaultParsed = ApproverHostService.parseArguments(
            ["/Applications/Gemini Web Studio.app/Contents/MacOS/GeminiWebStudio", "--run-approver"],
            homeDirectory: home
        )
        #expect(defaultParsed.configPath == "/tmp/test-home/.config/gemini-auto-approver/config.json")
        #expect(defaultParsed.extraArgs.isEmpty)

        let customParsed = ApproverHostService.parseArguments(
            [
                "GeminiWebStudio",
                "--run-approver",
                "--config", "/tmp/custom-approver.json",
                "--verbose",
            ],
            homeDirectory: home
        )
        #expect(customParsed.configPath == "/tmp/custom-approver.json")
        #expect(customParsed.extraArgs == ["--verbose"])
    }

    @Test
    func moduleManagerWritesStudioHostProgramArgumentsAndDetectsIt() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("approver-host-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let home = tempDir.appendingPathComponent("home")
        let studioExec = tempDir.appendingPathComponent("GeminiWebStudio")
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        try Data("#!/bin/sh\nexit 0\n".utf8).write(to: studioExec)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: studioExec.path)

        let manager = ModuleManager(
            homeDirectory: home,
            launchAgentsDirectory: home.appendingPathComponent("Library/LaunchAgents"),
            binDirectory: home.appendingPathComponent(".local/bin"),
            studioExecutableURL: studioExec,
            runCommand: { _, _ in CommandOutput(exitCode: 0, stdout: "", stderr: "") }
        )

        #expect(manager.isApproverUsingStudioHost() == false)

        let plistURL = try #require(manager.plistURL(for: .approve))
        try manager.writeLaunchAgentPlist(for: .approve, to: plistURL)

        #expect(manager.isApproverUsingStudioHost() == true)

        let data = try Data(contentsOf: plistURL)
        let dict = try #require(PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any])
        let args = try #require(dict["ProgramArguments"] as? [String])
        let expectedCfg = home.appendingPathComponent(".config/gemini-auto-approver/config.json").path
        #expect(args == [studioExec.path, "--run-approver", "--config", expectedCfg])
    }

    @Test
    func moduleManagerFallsBackToCLIWhenStudioExecutableNil() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("approver-fallback-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let home = tempDir.appendingPathComponent("home")
        let manager = ModuleManager(
            homeDirectory: home,
            launchAgentsDirectory: home.appendingPathComponent("Library/LaunchAgents"),
            binDirectory: home.appendingPathComponent(".local/bin"),
            studioExecutableURL: nil,
            runCommand: { _, _ in CommandOutput(exitCode: 0, stdout: "", stderr: "") }
        )

        let plistURL = try #require(manager.plistURL(for: .approve))
        try manager.writeLaunchAgentPlist(for: .approve, to: plistURL)

        #expect(manager.isApproverUsingStudioHost() == false)
    }

    @Test
    func liveHostCheckDetectsDriftedLaunchdProgramAndRestartBootoutsAndBootstraps() async throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("approver-drift-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let home = tempDir.appendingPathComponent("home")
        let studioExec = tempDir.appendingPathComponent("GeminiWebStudio")
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        try Data("#!/bin/sh\nexit 0\n".utf8).write(to: studioExec)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: studioExec.path)

        final class MockLaunchctl: @unchecked Sendable {
            private let lock = NSLock()
            var liveProgram: String = "/Users/jack/.local/bin/gemini-auto-approve"
            var calls: [[String]] = []
            func record(_ args: [String]) -> String {
                lock.lock()
                defer { lock.unlock() }
                calls.append(args)
                return liveProgram
            }
            func setLiveProgram(_ p: String) {
                lock.lock()
                liveProgram = p
                lock.unlock()
            }
            func snapshotCalls() -> [[String]] {
                lock.lock()
                defer { lock.unlock() }
                return calls
            }
        }

        let mock = MockLaunchctl()
        let manager = ModuleManager(
            homeDirectory: home,
            launchAgentsDirectory: home.appendingPathComponent("Library/LaunchAgents"),
            binDirectory: home.appendingPathComponent(".local/bin"),
            studioExecutableURL: studioExec,
            uid: 501,
            retryBackoffMilliseconds: 0,
            runCommand: { _, args in
                let prog = mock.record(args)
                if args.first == "print" {
                    return CommandOutput(exitCode: 0, stdout: "state = running\npid = 26610\nprogram = \(prog)\n", stderr: "")
                }
                return CommandOutput(exitCode: 0, stdout: "", stderr: "")
            }
        )

        let plistURL = try #require(manager.plistURL(for: .approve))
        try manager.writeLaunchAgentPlist(for: .approve, to: plistURL)

        // Plist says Studio host, but live launchd program drifted to old CLI -> must return false
        #expect(manager.isApproverUsingStudioHost() == true)
        #expect(await manager.isApproverUsingStudioHostLive() == false)

        // Restart must detect program mismatch and run bootout + bootstrap (not kickstart -k)
        let msg = try await manager.perform(.approve, action: .restart)
        #expect(msg.contains("reloaded"))
        let calls = mock.snapshotCalls()
        #expect(calls.contains(["bootout", "gui/501/com.gemini-auto-approver.watch"]))
        #expect(calls.contains(["bootstrap", "gui/501", plistURL.path]))
        #expect(!calls.contains(["kickstart", "-k", "gui/501/com.gemini-auto-approver.watch"]))

        // Once launchd reports the Studio executable, live check returns true
        mock.setLiveProgram(studioExec.path)
        #expect(await manager.isApproverUsingStudioHostLive() == true)
    }

    @Test
    func buildForwardedArgumentsSupportsDoctorOnceWatchAndTopLevelFlags() {
        let home = URL(fileURLWithPath: "/tmp/test-home")
        let defaultCfg = "/tmp/test-home/.config/gemini-auto-approver/config.json"

        // Default (no subcommand) -> watch + --config
        #expect(
            ApproverHostService.buildForwardedArguments(
                ["GeminiWebStudio", "--run-approver"],
                homeDirectory: home,
                fileExists: { _ in true }
            ) == ["watch", "--config", defaultCfg]
        )

        // doctor -> forwards doctor subcommand instead of prepending watch
        #expect(
            ApproverHostService.buildForwardedArguments(
                ["GeminiWebStudio", "--run-approver", "doctor", "--json"],
                homeDirectory: home,
                fileExists: { _ in true }
            ) == ["doctor", "--config", defaultCfg, "--json"]
        )

        // doctor when default config doesn't exist -> omits --config
        #expect(
            ApproverHostService.buildForwardedArguments(
                ["GeminiWebStudio", "--run-approver", "doctor"],
                homeDirectory: home,
                fileExists: { _ in false }
            ) == ["doctor"]
        )

        // once --dry-run -> forwards once subcommand cleanly
        #expect(
            ApproverHostService.buildForwardedArguments(
                ["GeminiWebStudio", "--run-approver", "once", "--dry-run"],
                homeDirectory: home,
                fileExists: { _ in true }
            ) == ["once", "--config", defaultCfg, "--dry-run"]
        )

        // explicit --config or --no-config is never duplicated
        #expect(
            ApproverHostService.buildForwardedArguments(
                ["GeminiWebStudio", "--run-approver", "watch", "--config", "/tmp/alt.json", "--interval", "2"],
                homeDirectory: home,
                fileExists: { _ in true }
            ) == ["watch", "--config", "/tmp/alt.json", "--interval", "2"]
        )
        #expect(
            ApproverHostService.buildForwardedArguments(
                ["GeminiWebStudio", "--run-approver", "doctor", "--no-config"],
                homeDirectory: home,
                fileExists: { _ in true }
            ) == ["doctor", "--no-config"]
        )

        // top-level --version / --help forwarded verbatim
        #expect(
            ApproverHostService.buildForwardedArguments(
                ["GeminiWebStudio", "--run-approver", "--version"],
                homeDirectory: home
            ) == ["--version"]
        )
    }

    @Test
    func launchAtLoginServiceManagesUserLaunchAgentPlist() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("launch-at-login-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let agentsDir = tempDir.appendingPathComponent("LaunchAgents")
        let appURL = tempDir.appendingPathComponent("Gemini Web Studio.app")
        final class RecordedLaunchctl: @unchecked Sendable {
            private let lock = NSLock()
            var calls: [[String]] = []
            func record(_ args: [String]) {
                lock.lock()
                defer { lock.unlock() }
                calls.append(args)
            }
            func snapshot() -> [[String]] {
                lock.lock()
                defer { lock.unlock() }
                return calls
            }
        }
        let recorded = RecordedLaunchctl()
        let service = LaunchAtLoginService(
            launchAgentsDirectory: agentsDir,
            appBundleURL: appURL,
            uid: 502,
            isAppBundleProvider: { true },
            runLaunchctl: { args in
                recorded.record(args)
                return 0
            }
        )

        let plistURL = agentsDir.appendingPathComponent("com.gemini-web-mcp.studio.plist")
        #expect(service.isEnabled() == false)

        try service.setEnabled(true)
        #expect(service.isEnabled() == true)
        let data = try Data(contentsOf: plistURL)
        let dict = try #require(PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any])
        #expect(dict["Label"] as? String == "com.gemini-web-mcp.studio")
        #expect(dict["ProgramArguments"] as? [String] == ["/usr/bin/open", "-g", appURL.path])
        #expect(dict["RunAtLoad"] as? Bool == true)
        #expect(dict["KeepAlive"] as? Bool == false)
        #expect(dict["LimitLoadToSessionType"] as? String == "Aqua")

        try service.setEnabled(false)
        #expect(service.isEnabled() == false)
        #expect(!FileManager.default.fileExists(atPath: plistURL.path))
        #expect(recorded.snapshot().contains(["bootout", "gui/502/com.gemini-web-mcp.studio"]))
    }

    @Test
    func moduleManagerWritesCookieRefreshPlistWithLogFileAndHeadlessLogSanitizesSecrets() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("cookie-refresh-plist-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let home = tempDir.appendingPathComponent("home")
        let studioExec = tempDir.appendingPathComponent("GeminiWebStudio")
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        try Data("#!/bin/sh\nexit 0\n".utf8).write(to: studioExec)

        let manager = ModuleManager(
            homeDirectory: home,
            launchAgentsDirectory: home.appendingPathComponent("Library/LaunchAgents"),
            binDirectory: home.appendingPathComponent(".local/bin"),
            studioExecutableURL: studioExec,
            runCommand: { _, _ in CommandOutput(exitCode: 0, stdout: "", stderr: "") }
        )

        try manager.writeCookieRefreshLaunchAgentPlist()
        let plistURL = manager.cookieRefreshPlistURL()
        let data = try Data(contentsOf: plistURL)
        let dict = try #require(PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any])

        let expectedLog = home.appendingPathComponent(".local/state/crouter/logs/gemini-cookie-refresh.log").path
        #expect(dict["Label"] as? String == "com.gemini-web-mcp.cookie-refresh")
        #expect(dict["ProgramArguments"] as? [String] == [studioExec.path, "--once"])
        #expect(dict["RunAtLoad"] as? Bool == false)
        #expect(dict["KeepAlive"] as? Bool == false)
        #expect(dict["StandardOutPath"] as? String == expectedLog)
        #expect(dict["StandardErrorPath"] as? String == expectedLog)

        let okLine = CookieRefreshService.formatHeadlessLogLine(
            for: CookieRefreshStatus(checkedAt: "2026-12-19T11:20:00Z", mode: "once", ok: true, pid: 42, verified: true, error: nil)
        )
        #expect(okLine == "[2026-12-19T11:20:00Z] cookie-refresh mode=once ok=true verified=true pid=42")

        let secretLine = CookieRefreshService.formatHeadlessLogLine(
            for: CookieRefreshStatus(checkedAt: "2026-12-19T11:20:00Z", mode: "once", ok: false, pid: 42, verified: false, error: "__Secure-1PSID=SECRET_VALUE")
        )
        #expect(!secretLine.contains("SECRET_VALUE"))
        #expect(secretLine.contains("redacted"))
    }

    @Test
    func runApproverHostSyncReturns127WhenBinaryMissingAndPropagatesNonZeroExitStatus() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("approver-sync-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let emptyHome = tempDir.appendingPathComponent("empty-home")
        try FileManager.default.createDirectory(at: emptyHome, withIntermediateDirectories: true)

        let missingExitCode = ApproverHostService.runApproverHostSync(
            arguments: ["GeminiWebStudio", "--run-approver", "doctor"],
            homeDirectory: emptyHome,
            environment: ["PATH": "/nonexistent"]
        )
        #expect(missingExitCode == 127)

        let failingHome = tempDir.appendingPathComponent("failing-home")
        let localBin = failingHome.appendingPathComponent(".local/bin")
        try FileManager.default.createDirectory(at: localBin, withIntermediateDirectories: true)
        let failingBinary = localBin.appendingPathComponent("gemini-auto-approve")
        try Data("#!/bin/sh\nexit 23\n".utf8).write(to: failingBinary)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: failingBinary.path)

        let failingExitCode = ApproverHostService.runApproverHostSync(
            arguments: ["GeminiWebStudio", "--run-approver", "once"],
            homeDirectory: failingHome
        )
        #expect(failingExitCode == 23)
    }

    @Test
    func apiInstallAndStartEnsureCookieRefreshLaunchAgentIdempotently() async throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("cookie-refresh-api-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let home = tempDir.appendingPathComponent("home")
        let binDir = home.appendingPathComponent(".local/bin")
        let studioExec = tempDir.appendingPathComponent("GeminiWebStudio")
        let apiBin = binDir.appendingPathComponent("gemini-web-gateway")
        try FileManager.default.createDirectory(at: binDir, withIntermediateDirectories: true)
        try Data("#!/bin/sh\nexit 0\n".utf8).write(to: studioExec)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: studioExec.path)
        try Data("#!/bin/sh\nexit 0\n".utf8).write(to: apiBin)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: apiBin.path)

        final class RecordedCalls: @unchecked Sendable {
            private let lock = NSLock()
            var calls: [[String]] = []
            var cookieRefreshLoaded = false
            func record(_ args: [String]) {
                lock.lock()
                defer { lock.unlock() }
                calls.append(args)
                if args.first == "bootstrap", let path = args.last, path.hasSuffix("com.gemini-web-mcp.cookie-refresh.plist") {
                    cookieRefreshLoaded = true
                }
                if args.first == "bootout", let target = args.last, target.hasSuffix("com.gemini-web-mcp.cookie-refresh") {
                    cookieRefreshLoaded = false
                }
            }
            func isLoaded() -> Bool {
                lock.lock()
                defer { lock.unlock() }
                return cookieRefreshLoaded
            }
            func snapshot() -> [[String]] {
                lock.lock()
                defer { lock.unlock() }
                return calls
            }
        }

        let recorded = RecordedCalls()
        let manager = ModuleManager(
            homeDirectory: home,
            launchAgentsDirectory: home.appendingPathComponent("Library/LaunchAgents"),
            binDirectory: binDir,
            studioExecutableURL: studioExec,
            uid: 501,
            retryBackoffMilliseconds: 0,
            runCommand: { _, args in
                recorded.record(args)
                if args == ["print", "gui/501/com.gemini-web-mcp.cookie-refresh"] {
                    if recorded.isLoaded() {
                        return CommandOutput(
                            exitCode: 0,
                            stdout: "state = waiting\nprogram = \(studioExec.path)\n",
                            stderr: ""
                        )
                    }
                    return CommandOutput(exitCode: 1, stdout: "", stderr: "Could not find service")
                }
                return CommandOutput(exitCode: 0, stdout: "", stderr: "")
            }
        )

        _ = try await manager.perform(.api, action: .install)
        let cookiePlist = manager.cookieRefreshPlistURL()
        #expect(FileManager.default.fileExists(atPath: cookiePlist.path))
        #expect(recorded.snapshot().contains(["bootstrap", "gui/501", cookiePlist.path]))

        let countAfterInstall = recorded.snapshot().count
        _ = try await manager.perform(.api, action: .start)
        let callsAfterStart = Array(recorded.snapshot().dropFirst(countAfterInstall))
        #expect(!callsAfterStart.contains(["bootout", "gui/501/com.gemini-web-mcp.cookie-refresh"]))
        #expect(!callsAfterStart.contains(["bootstrap", "gui/501", cookiePlist.path]))
    }
}
