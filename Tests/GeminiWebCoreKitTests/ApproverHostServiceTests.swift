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
}
