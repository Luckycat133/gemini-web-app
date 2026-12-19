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
}
