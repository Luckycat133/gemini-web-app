import Foundation
import XCTest
@testable import GeminiWebCoreKit

private final class RecordedCommands: @unchecked Sendable {
    private let lock = NSLock()
    private var calls: [(String, [String])] = []

    func append(_ exe: String, _ args: [String]) {
        lock.lock()
        calls.append((exe, args))
        lock.unlock()
    }

    func snapshot() -> [(String, [String])] {
        lock.lock()
        defer { lock.unlock() }
        return calls
    }
}

final class ModuleManagerTests: XCTestCase {
    private var tempHome: URL!
    private var launchAgentsDir: URL!
    private var binDir: URL!

    override func setUpWithError() throws {
        tempHome = FileManager.default.temporaryDirectory
            .appendingPathComponent("module-mgr-\(UUID().uuidString)", isDirectory: true)
        launchAgentsDir = tempHome.appendingPathComponent("Library/LaunchAgents", isDirectory: true)
        binDir = tempHome.appendingPathComponent(".local/bin", isDirectory: true)
        try FileManager.default.createDirectory(at: launchAgentsDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: binDir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        if let tempHome {
            try? FileManager.default.removeItem(at: tempHome)
        }
    }

    private func makeExecutable(_ name: String) throws -> URL {
        let url = binDir.appendingPathComponent(name)
        try Data("#!/bin/sh\necho \(name) 0.1.9\n".utf8).write(to: url)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
        return url
    }

    func testParseLaunchctlPrintRunningAndStopped() {
        let runningOut = """
        gui/501/com.gemini-web-mcp.gateway = {
            state = running
            pid = 42421
        }
        """
        let parsed = ModuleManager.parseLaunchctlPrint(runningOut)
        XCTAssertTrue(parsed.running)
        XCTAssertEqual(parsed.pid, 42421)

        let stoppedOut = """
        gui/501/com.gemini-web-mcp.gateway = {
            state = not running
        }
        """
        let stopped = ModuleManager.parseLaunchctlPrint(stoppedOut)
        XCTAssertFalse(stopped.running)
        XCTAssertNil(stopped.pid)
    }

    func testWriteAPIPlistCoordinatesMacApprovalsWithApproverPresence() throws {
        _ = try makeExecutable("gemini-web-gateway")
        let mgr = ModuleManager(
            homeDirectory: tempHome,
            launchAgentsDirectory: launchAgentsDir,
            binDirectory: binDir,
            uid: 501
        )
        let apiPlist = try XCTUnwrap(mgr.plistURL(for: .api))
        let approvePlist = try XCTUnwrap(mgr.plistURL(for: .approve))

        // Without approver plist, gateway enables built-in mac app approvals.
        try mgr.writeLaunchAgentPlist(for: .api, to: apiPlist)
        var raw = try Data(contentsOf: apiPlist)
        var dict = try XCTUnwrap(PropertyListSerialization.propertyList(from: raw, format: nil) as? [String: Any])
        var env = try XCTUnwrap(dict["EnvironmentVariables"] as? [String: String])
        XCTAssertEqual(env["GEMINI_TASK_MAC_APP_APPROVALS"], "true")

        // When approver plist exists, gateway sets GEMINI_TASK_MAC_APP_APPROVALS=false to avoid double-clicking.
        try mgr.writeLaunchAgentPlist(for: .approve, to: approvePlist)
        try mgr.writeLaunchAgentPlist(for: .api, to: apiPlist)
        raw = try Data(contentsOf: apiPlist)
        dict = try XCTUnwrap(PropertyListSerialization.propertyList(from: raw, format: nil) as? [String: Any])
        env = try XCTUnwrap(dict["EnvironmentVariables"] as? [String: String])
        XCTAssertEqual(env["GEMINI_TASK_MAC_APP_APPROVALS"], "false")
    }

    func testInstallStartStopUninstallServiceUsesMockedRunner() async throws {
        _ = try makeExecutable("gemini-web-gateway")
        let recorder = RecordedCommands()
        let mgr = ModuleManager(
            homeDirectory: tempHome,
            launchAgentsDirectory: launchAgentsDir,
            binDirectory: binDir,
            uid: 501
        ) { exe, args in
            recorder.append(exe, args)
            if args.first == "print" {
                return CommandOutput(exitCode: 0, stdout: "state = running\npid = 9999\n", stderr: "")
            }
            if args.first == "--version" {
                return CommandOutput(exitCode: 0, stdout: "gemini-web-gateway 0.1.9\n", stderr: "")
            }
            return CommandOutput(exitCode: 0, stdout: "", stderr: "")
        }

        let installMsg = try await mgr.perform(.api, action: .install)
        XCTAssertTrue(installMsg.contains("installed and started"))
        let apiPlist = try XCTUnwrap(mgr.plistURL(for: .api))
        XCTAssertTrue(FileManager.default.fileExists(atPath: apiPlist.path))

        let status = await mgr.status(for: .api)
        XCTAssertEqual(status.state, .running)
        XCTAssertEqual(status.pid, 9999)
        XCTAssertEqual(status.version, "0.1.9")

        _ = try await mgr.perform(.api, action: .restart)
        _ = try await mgr.perform(.api, action: .stop)
        _ = try await mgr.perform(.api, action: .uninstall)
        XCTAssertFalse(FileManager.default.fileExists(atPath: apiPlist.path))

        let recorded = recorder.snapshot()
        XCTAssertTrue(recorded.contains { $0.0 == "/bin/launchctl" && $0.1 == ["bootstrap", "gui/501", apiPlist.path] })
        XCTAssertTrue(recorded.contains { $0.0 == "/bin/launchctl" && $0.1 == ["kickstart", "-k", "gui/501/com.gemini-web-mcp.gateway"] })
        XCTAssertTrue(recorded.contains { $0.0 == "/bin/launchctl" && $0.1 == ["bootout", "gui/501/com.gemini-web-mcp.gateway"] })
    }

    func testMCPClientDetectionRegisterAndUnregisterCreatesBackup() async throws {
        _ = try makeExecutable("gemini-web-mcp")
        let claudeConfig = tempHome.appendingPathComponent(".claude.json")
        try Data(#"{"mcpServers":{"other":{"command":"/bin/echo"}}}"#.utf8).write(to: claudeConfig)

        let mgr = ModuleManager(
            homeDirectory: tempHome,
            launchAgentsDirectory: launchAgentsDir,
            binDirectory: binDir,
            uid: 501
        )

        let before = mgr.detectMCPClients().first { $0.id == "claude-code" }
        XCTAssertEqual(before?.detected, true)
        XCTAssertEqual(before?.registered, false)

        let regMsg = try await mgr.perform(.mcp, action: .install)
        XCTAssertTrue(regMsg.contains("Registered"))
        XCTAssertTrue(FileManager.default.fileExists(atPath: claudeConfig.appendingPathExtension("bak").path))

        let afterReg = mgr.detectMCPClients().first { $0.id == "claude-code" }
        XCTAssertEqual(afterReg?.registered, true)

        let unregMsg = try await mgr.perform(.mcp, action: .uninstall)
        XCTAssertTrue(unregMsg.contains("Unregistered"))

        let afterUnreg = mgr.detectMCPClients().first { $0.id == "claude-code" }
        XCTAssertEqual(afterUnreg?.registered, false)

        // Ensure unrelated MCP servers remain intact and original .bak was preserved.
        let data = try Data(contentsOf: claudeConfig)
        let root = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        let servers = try XCTUnwrap(root["mcpServers"] as? [String: Any])
        XCTAssertNotNil(servers["other"])

        let backupData = try Data(contentsOf: claudeConfig.appendingPathExtension("bak"))
        let backupRoot = try XCTUnwrap(JSONSerialization.jsonObject(with: backupData) as? [String: Any])
        let backupServers = try XCTUnwrap(backupRoot["mcpServers"] as? [String: Any])
        XCTAssertNil(backupServers["gemini-web-mcp"])
    }

    func testApproverInstallReconcilesGatewayPlistAndPreservesCustomEnv() async throws {
        _ = try makeExecutable("gemini-web-gateway")
        _ = try makeExecutable("gemini-auto-approve")

        let mgr = ModuleManager(
            homeDirectory: tempHome,
            launchAgentsDirectory: launchAgentsDir,
            binDirectory: binDir,
            uid: 501
        ) { _, _ in
            CommandOutput(exitCode: 0, stdout: "", stderr: "")
        }

        // Write initial API plist with custom GEMINI_GATEWAY_API_KEY
        let apiPlist = try XCTUnwrap(mgr.plistURL(for: .api))
        let initialPlist: [String: Any] = [
            "Label": "com.gemini-web-mcp.gateway",
            "EnvironmentVariables": [
                "GEMINI_GATEWAY_API_KEY": "secret-custom-key",
                "GEMINI_TASK_MAC_APP_APPROVALS": "true",
            ],
        ]
        let rawInit = try PropertyListSerialization.data(fromPropertyList: initialPlist, format: .xml, options: 0)
        try rawInit.write(to: apiPlist)

        // Installing approve should reconcile API plist to false while keeping GEMINI_GATEWAY_API_KEY
        _ = try await mgr.perform(.approve, action: .install)
        let updatedData = try Data(contentsOf: apiPlist)
        let updatedDict = try XCTUnwrap(PropertyListSerialization.propertyList(from: updatedData, format: nil) as? [String: Any])
        let updatedEnv = try XCTUnwrap(updatedDict["EnvironmentVariables"] as? [String: String])
        XCTAssertEqual(updatedEnv["GEMINI_TASK_MAC_APP_APPROVALS"], "false")
        XCTAssertEqual(updatedEnv["GEMINI_GATEWAY_API_KEY"], "secret-custom-key")
    }

    func testApprovePlistIncludesAquaAndInteractiveAndReconcilePreservesProgramArguments() async throws {
        _ = try makeExecutable("gemini-web-gateway")
        _ = try makeExecutable("gemini-auto-approve")

        final class AttemptCounter: @unchecked Sendable {
            private let lock = NSLock()
            var apiBootAttempts = 0
            func nextApiBoot() -> Int {
                lock.lock()
                defer { lock.unlock() }
                apiBootAttempts += 1
                return apiBootAttempts
            }
        }

        let counter = AttemptCounter()
        let mgr = ModuleManager(
            homeDirectory: tempHome,
            launchAgentsDirectory: launchAgentsDir,
            binDirectory: binDir,
            uid: 501,
            retryBackoffMilliseconds: 1
        ) { _, args in
            if args.first == "print" {
                return CommandOutput(exitCode: 0, stdout: "state = running\npid = 777\n", stderr: "")
            }
            if args.first == "bootstrap", args.last?.hasSuffix("com.gemini-web-mcp.gateway.plist") == true {
                // Fail first 2 bootstrap attempts after bootout, succeed on 3rd
                let attempt = counter.nextApiBoot()
                if attempt < 3 {
                    return CommandOutput(exitCode: 5, stdout: "", stderr: "Input/output error")
                }
            }
            return CommandOutput(exitCode: 0, stdout: "", stderr: "")
        }

        let customArgs = [binDir.appendingPathComponent("gemini-web-gateway").path, "--host", "0.0.0.0", "--port", "19090", "--log-level", "info"]
        let apiPlist = try XCTUnwrap(mgr.plistURL(for: .api))
        let initialPlist: [String: Any] = [
            "Label": "com.gemini-web-mcp.gateway",
            "ProgramArguments": customArgs,
            "EnvironmentVariables": [
                "GEMINI_TASK_MAC_APP_APPROVALS": "true",
            ],
        ]
        try PropertyListSerialization.data(fromPropertyList: initialPlist, format: .xml, options: 0).write(to: apiPlist)

        _ = try await mgr.perform(.approve, action: .install)

        // Verify retry happened on reconciled gateway bootstrap
        XCTAssertEqual(counter.apiBootAttempts, 3)

        // Verify .approve plist has Aqua + Interactive
        let approvePlist = try XCTUnwrap(mgr.plistURL(for: .approve))
        let approveDict = try XCTUnwrap(PropertyListSerialization.propertyList(from: Data(contentsOf: approvePlist), format: nil) as? [String: Any])
        XCTAssertEqual(approveDict["LimitLoadToSessionType"] as? String, "Aqua")
        XCTAssertEqual(approveDict["ProcessType"] as? String, "Interactive")

        // Verify custom ProgramArguments were preserved on reconcile
        let updatedApiDict = try XCTUnwrap(PropertyListSerialization.propertyList(from: Data(contentsOf: apiPlist), format: nil) as? [String: Any])
        XCTAssertEqual(updatedApiDict["ProgramArguments"] as? [String], customArgs)

        // Verify writeLaunchAgentPlist(.api) also preserves custom ProgramArguments
        try mgr.writeLaunchAgentPlist(for: .api, to: apiPlist)
        let rewrittenApiDict = try XCTUnwrap(PropertyListSerialization.propertyList(from: Data(contentsOf: apiPlist), format: nil) as? [String: Any])
        XCTAssertEqual(rewrittenApiDict["ProgramArguments"] as? [String], customArgs)
    }

    func testMCPActionHandlesZeroClientsInvalidJSONAndPreservesUnrelatedGeminiServer() async throws {
        _ = try makeExecutable("gemini-web-mcp")
        let mgr = ModuleManager(
            homeDirectory: tempHome,
            launchAgentsDirectory: launchAgentsDir,
            binDirectory: binDir,
            uid: 501
        )

        // 0 detected MCP clients must error instead of claiming "already registered"
        do {
            _ = try await mgr.perform(.mcp, action: .install)
            XCTFail("Expected error when no MCP clients are detected")
        } catch let err as ModuleManagerError {
            XCTAssertTrue(err.localizedDescription.contains("No supported MCP client"))
        }

        // Invalid JSON client config must report parse error instead of "already registered"
        let claudeConfig = tempHome.appendingPathComponent(".claude.json")
        try Data("{ invalid json".utf8).write(to: claudeConfig)
        do {
            _ = try await mgr.perform(.mcp, action: .install)
            XCTFail("Expected JSON parse error")
        } catch let err as ModuleManagerError {
            XCTAssertTrue(err.localizedDescription.localizedCaseInsensitiveContains("invalid") || err.localizedDescription.localizedCaseInsensitiveContains("json"))
        }

        // Unrelated "gemini" server must NOT be falsely detected or removed on uninstall
        let unrelatedConfig = """
        {
          "mcpServers": {
            "gemini": {"command": "/usr/local/bin/google-gemini-api-mcp", "args": []},
            "gemini-web-mcp": {"command": "\(binDir.appendingPathComponent("gemini-web-mcp").path)", "args": []}
          }
        }
        """
        try Data(unrelatedConfig.utf8).write(to: claudeConfig)

        let unregMsg = try await mgr.perform(.mcp, action: .uninstall)
        XCTAssertTrue(unregMsg.contains("Unregistered"))

        let afterData = try Data(contentsOf: claudeConfig)
        let root = try XCTUnwrap(JSONSerialization.jsonObject(with: afterData) as? [String: Any])
        let servers = try XCTUnwrap(root["mcpServers"] as? [String: Any])
        XCTAssertNil(servers["gemini-web-mcp"])
        XCTAssertNotNil(servers["gemini"])
    }

    func testMCPDetectionAndUninstallPreserveGeminiWebSearchServer() async throws {
        _ = try makeExecutable("gemini-web-mcp")
        let claudeConfig = tempHome.appendingPathComponent(".claude.json")
        let onlySearchConfig = """
        {
          "mcpServers": {
            "gemini-web-search": {"command": "/usr/local/bin/gemini-web-search", "args": []}
          }
        }
        """
        try Data(onlySearchConfig.utf8).write(to: claudeConfig)

        let mgr = ModuleManager(
            homeDirectory: tempHome,
            launchAgentsDirectory: launchAgentsDir,
            binDirectory: binDir,
            uid: 501
        )

        // Must NOT treat unrelated "gemini-web-search" as gemini-web-mcp
        let detected = mgr.detectMCPClients().first { $0.id == "claude-code" }
        XCTAssertEqual(detected?.detected, true)
        XCTAssertEqual(detected?.registered, false)

        // Registering and then unregistering must preserve "gemini-web-search"
        _ = try await mgr.perform(.mcp, action: .install)
        _ = try await mgr.perform(.mcp, action: .uninstall)

        let afterData = try Data(contentsOf: claudeConfig)
        let root = try XCTUnwrap(JSONSerialization.jsonObject(with: afterData) as? [String: Any])
        let servers = try XCTUnwrap(root["mcpServers"] as? [String: Any])
        XCTAssertNil(servers["gemini-web-mcp"])
        XCTAssertNotNil(servers["gemini-web-search"])
    }

    func testReconcileGatewayApprovalFlagWithCustomBinaryPath() async throws {
        // Deliberately do NOT install default binDir/gemini-web-gateway; only custom path exists.
        _ = try makeExecutable("gemini-auto-approve")
        let customBinDir = tempHome.appendingPathComponent("custom-bin", isDirectory: true)
        try FileManager.default.createDirectory(at: customBinDir, withIntermediateDirectories: true)
        let customGatewayBin = customBinDir.appendingPathComponent("my-custom-gateway")
        try Data("#!/bin/sh\necho custom-gw 0.1.14\n".utf8).write(to: customGatewayBin)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: customGatewayBin.path)

        let mgr = ModuleManager(
            homeDirectory: tempHome,
            launchAgentsDirectory: launchAgentsDir,
            binDirectory: binDir,
            uid: 501,
            retryBackoffMilliseconds: 1
        ) { _, _ in
            CommandOutput(exitCode: 0, stdout: "", stderr: "")
        }

        let customArgs = [customGatewayBin.path, "--host", "127.0.0.1", "--port", "18090"]
        let apiPlist = try XCTUnwrap(mgr.plistURL(for: .api))
        let initialPlist: [String: Any] = [
            "Label": "com.gemini-web-mcp.gateway",
            "ProgramArguments": customArgs,
            "EnvironmentVariables": [
                "GEMINI_TASK_MAC_APP_APPROVALS": "true",
            ],
        ]
        try PropertyListSerialization.data(fromPropertyList: initialPlist, format: .xml, options: 0).write(to: apiPlist)

        // Installing approve must reconcile GEMINI_TASK_MAC_APP_APPROVALS to "false" despite missing default binary
        _ = try await mgr.perform(.approve, action: .install)
        let afterInstall = try XCTUnwrap(PropertyListSerialization.propertyList(from: Data(contentsOf: apiPlist), format: nil) as? [String: Any])
        let envAfterInstall = try XCTUnwrap(afterInstall["EnvironmentVariables"] as? [String: String])
        XCTAssertEqual(envAfterInstall["GEMINI_TASK_MAC_APP_APPROVALS"], "false")
        XCTAssertEqual(afterInstall["ProgramArguments"] as? [String], customArgs)

        // Uninstalling approve must reconcile GEMINI_TASK_MAC_APP_APPROVALS back to "true"
        _ = try await mgr.perform(.approve, action: .uninstall)
        let afterUninstall = try XCTUnwrap(PropertyListSerialization.propertyList(from: Data(contentsOf: apiPlist), format: nil) as? [String: Any])
        let envAfterUninstall = try XCTUnwrap(afterUninstall["EnvironmentVariables"] as? [String: String])
        XCTAssertEqual(envAfterUninstall["GEMINI_TASK_MAC_APP_APPROVALS"], "true")
        XCTAssertEqual(afterUninstall["ProgramArguments"] as? [String], customArgs)
    }

    func testEnsureCookieRefreshLaunchAgentMigratesLegacyStartIntervalPlist() async throws {
        let studioApp = binDir.appendingPathComponent("Gemini Web Studio.app/Contents/MacOS/Gemini Web Studio")
        try FileManager.default.createDirectory(at: studioApp.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("#!/bin/sh\nexit 0\n".utf8).write(to: studioApp)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: studioApp.path)

        let recorder = RecordedCommands()
        let mgr = ModuleManager(
            homeDirectory: tempHome,
            launchAgentsDirectory: launchAgentsDir,
            binDirectory: binDir,
            uid: 501,
            retryBackoffMilliseconds: 1
        ) { exe, args in
            recorder.append(exe, args)
            if args.first == "print" {
                return CommandOutput(
                    exitCode: 0,
                    stdout: "state = not running\nprogram = \(studioApp.path)\n",
                    stderr: ""
                )
            }
            return CommandOutput(exitCode: 0, stdout: "", stderr: "")
        }

        let studioExec = try XCTUnwrap(mgr.studioExecutableURL)
        let plistURL = mgr.cookieRefreshPlistURL()
        let legacyPlist: [String: Any] = [
            "Label": ModuleManager.cookieRefreshLabel,
            "ProgramArguments": [studioExec.path, "--once"],
            "StartInterval": 2400,
            "KeepAlive": true,
        ]
        let rawLegacy = try PropertyListSerialization.data(fromPropertyList: legacyPlist, format: .xml, options: 0)
        try rawLegacy.write(to: plistURL)

        let installed = await mgr.ensureCookieRefreshLaunchAgentInstalled()
        XCTAssertTrue(installed)

        let migratedData = try Data(contentsOf: plistURL)
        let migratedDict = try XCTUnwrap(
            PropertyListSerialization.propertyList(from: migratedData, format: nil) as? [String: Any]
        )
        XCTAssertNil(migratedDict["StartInterval"])
        XCTAssertEqual(migratedDict["KeepAlive"] as? Bool, false)
        XCTAssertEqual(migratedDict["ProgramArguments"] as? [String], [studioExec.path, "--once"])

        let recorded = recorder.snapshot()
        XCTAssertTrue(recorded.contains { $0.0 == "/bin/launchctl" && $0.1 == ["bootout", "gui/501/\(ModuleManager.cookieRefreshLabel)"] })
        XCTAssertTrue(recorded.contains { $0.0 == "/bin/launchctl" && $0.1 == ["bootstrap", "gui/501", plistURL.path] })
    }

    func testAntigravityPrefersConfigPathAndPreservesSymlink() async throws {
        _ = try makeExecutable("gemini-web-mcp")
        let realDir = tempHome.appendingPathComponent("real-config", isDirectory: true)
        try FileManager.default.createDirectory(at: realDir, withIntermediateDirectories: true)
        let realFile = realDir.appendingPathComponent("mcp_config.json")
        try Data(#"{"mcpServers":{}}"#.utf8).write(to: realFile)

        let antigravityDir = tempHome.appendingPathComponent(".gemini/config", isDirectory: true)
        try FileManager.default.createDirectory(at: antigravityDir, withIntermediateDirectories: true)
        let linkURL = antigravityDir.appendingPathComponent("mcp_config.json")
        try FileManager.default.createSymbolicLink(at: linkURL, withDestinationURL: realFile)

        let mgr = ModuleManager(
            homeDirectory: tempHome,
            launchAgentsDirectory: launchAgentsDir,
            binDirectory: binDir,
            uid: 501
        )
        let detected = mgr.detectMCPClients().first { $0.id == "antigravity" }
        XCTAssertEqual(detected?.detected, true)
        XCTAssertEqual(detected?.configPath, linkURL.path)

        try mgr.registerMCPClient(id: "antigravity")
        let attrs = try FileManager.default.attributesOfItem(atPath: linkURL.path)
        XCTAssertEqual(attrs[.type] as? FileAttributeType, .typeSymbolicLink)
        let realData = try Data(contentsOf: realFile)
        let root = try XCTUnwrap(JSONSerialization.jsonObject(with: realData) as? [String: Any])
        let servers = try XCTUnwrap(root["mcpServers"] as? [String: Any])
        XCTAssertNotNil(servers["gemini-web-mcp"])

        try mgr.unregisterMCPClient(id: "antigravity")
        let attrsAfter = try FileManager.default.attributesOfItem(atPath: linkURL.path)
        XCTAssertEqual(attrsAfter[.type] as? FileAttributeType, .typeSymbolicLink)
    }

    func testCookieRefreshLaunchAgentPlistAndEnsureInstalled() async throws {
        let studioExec = tempHome.appendingPathComponent("GeminiWebStudio")
        try Data("#!/bin/sh\nexit 0\n".utf8).write(to: studioExec)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: studioExec.path)

        let mgr = ModuleManager(
            homeDirectory: tempHome,
            launchAgentsDirectory: launchAgentsDir,
            binDirectory: binDir,
            studioExecutableURL: studioExec,
            uid: 501,
            retryBackoffMilliseconds: 1
        ) { _, _ in
            CommandOutput(exitCode: 0, stdout: "", stderr: "")
        }

        let ok = await mgr.ensureCookieRefreshLaunchAgentInstalled()
        XCTAssertTrue(ok)
        let plistURL = mgr.cookieRefreshPlistURL()
        XCTAssertTrue(FileManager.default.fileExists(atPath: plistURL.path))
        let dict = try XCTUnwrap(PropertyListSerialization.propertyList(from: Data(contentsOf: plistURL), format: nil) as? [String: Any])
        XCTAssertEqual(dict["KeepAlive"] as? Bool, false)
        XCTAssertEqual(dict["RunAtLoad"] as? Bool, false)
        XCTAssertNil(dict["StartInterval"])
        XCTAssertEqual(dict["ProgramArguments"] as? [String], [studioExec.path, "--once"])
    }

    func testGatewayLaunchAgentDefaultsUpstreamTimeoutToZeroAndPreservesExisting() throws {
        let mgr = ModuleManager(
            homeDirectory: tempHome,
            launchAgentsDirectory: launchAgentsDir,
            binDirectory: binDir,
            uid: 501,
            retryBackoffMilliseconds: 1
        ) { _, _ in
            CommandOutput(exitCode: 0, stdout: "", stderr: "")
        }
        let apiPlist = try XCTUnwrap(mgr.plistURL(for: .api))
        try mgr.writeLaunchAgentPlist(for: .api, to: apiPlist)
        let dict = try XCTUnwrap(PropertyListSerialization.propertyList(from: Data(contentsOf: apiPlist), format: nil) as? [String: Any])
        let env = try XCTUnwrap(dict["EnvironmentVariables"] as? [String: String])
        XCTAssertEqual(env["GEMINI_API_UPSTREAM_TIMEOUT"], "0")

        var customDict = dict
        var customEnv = env
        customEnv["GEMINI_API_UPSTREAM_TIMEOUT"] = "45"
        customDict["EnvironmentVariables"] = customEnv
        let customData = try PropertyListSerialization.data(fromPropertyList: customDict, format: .xml, options: 0)
        try customData.write(to: apiPlist)

        try mgr.writeLaunchAgentPlist(for: .api, to: apiPlist)
        let preservedDict = try XCTUnwrap(PropertyListSerialization.propertyList(from: Data(contentsOf: apiPlist), format: nil) as? [String: Any])
        let preservedEnv = try XCTUnwrap(preservedDict["EnvironmentVariables"] as? [String: String])
        XCTAssertEqual(preservedEnv["GEMINI_API_UPSTREAM_TIMEOUT"], "45")
    }

    func testRunProcessEscalatesToSIGKILLOnTimeout() async {
        let start = Date()
        let out = await ModuleManager.runProcess(
            executable: "/usr/bin/python3",
            arguments: ["-c", "import signal, time; signal.signal(signal.SIGTERM, signal.SIG_IGN); time.sleep(10)"],
            timeoutSeconds: 0.2,
            killGraceSeconds: 0.2
        )
        let elapsed = Date().timeIntervalSince(start)
        XCTAssertNotEqual(out.exitCode, 0)
        XCTAssertLessThan(elapsed, 3.0)
    }
}
