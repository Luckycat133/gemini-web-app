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
}
