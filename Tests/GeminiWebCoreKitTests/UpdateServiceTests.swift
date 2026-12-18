import Foundation
@testable import GeminiWebCoreKit
import XCTest

final class UpdateServiceTests: XCTestCase {
    func testParseCodeSigningRecognizesStableDeveloperID() {
        let dv = """
        Identifier=com.openai.codex
        Authority=Developer ID Application: OpenAI OpCo, LLC (2DC432GLL2)
        Authority=Developer ID Certification Authority
        TeamIdentifier=2DC432GLL2
        """
        let dr = """
        designated => identifier "com.openai.codex" and certificate leaf[subject.OU] = "2DC432GLL2"
        """
        let parsed = UpdateService.parseCodeSigning(dvOutput: dv, drOutput: dr)
        XCTAssertTrue(parsed.isStableSigned)
        XCTAssertEqual(parsed.authority, "Developer ID Application: OpenAI OpCo, LLC (2DC432GLL2)")
    }

    func testParseCodeSigningFlagsAdhocCDHashAsUnstable() {
        let dv = """
        Identifier=com.gemini-web-mcp.studio
        Signature=adhoc
        TeamIdentifier=not set
        """
        let dr = """
        # designated => cdhash H"8d2316c5834a669773d709cc21622636b101d214"
        """
        let parsed = UpdateService.parseCodeSigning(dvOutput: dv, drOutput: dr)
        XCTAssertFalse(parsed.isStableSigned)
        XCTAssertTrue(parsed.authority.lowercased().contains("ad-hoc"))
    }

    func testCheckForUpdatesReportsBehindCommitsUsingMockedRunner() async throws {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("studio-upd-\(UUID().uuidString)")
        let scripts = tmp.appendingPathComponent("scripts")
        try FileManager.default.createDirectory(at: scripts, withIntermediateDirectories: true)
        FileManager.default.createFile(atPath: scripts.appendingPathComponent("bundle_app.sh").path, contents: Data())
        defer { try? FileManager.default.removeItem(at: tmp) }

        let service = UpdateService(
            appBundlePath: "/tmp/Gemini Web Studio.app",
            repoPath: tmp.path,
            runner: { exe, args, _, _ in
                if exe.hasSuffix("codesign") && args.first == "-dv" {
                    return ProcessResult(exitCode: 0, stdout: "", stderr: "Authority=Gemini Web Studio Local Signing\n")
                }
                if exe.hasSuffix("codesign") && args.first == "-dr" {
                    return ProcessResult(exitCode: 0, stdout: "designated => identifier \"com.gemini-web-mcp.studio\" and certificate leaf[subject.CN] = \"Gemini Web Studio Local Signing\"\n", stderr: "")
                }
                if args.prefix(2) == ["rev-parse", "--short"] {
                    return ProcessResult(exitCode: 0, stdout: "abc1234\n", stderr: "")
                }
                if args.prefix(2) == ["status", "--porcelain"] {
                    return ProcessResult(exitCode: 0, stdout: "", stderr: "")
                }
                if args.first == "fetch" {
                    return ProcessResult(exitCode: 0, stdout: "", stderr: "")
                }
                if args.first == "rev-list" {
                    return ProcessResult(exitCode: 0, stdout: "3\n", stderr: "")
                }
                if args.first == "log" {
                    return ProcessResult(exitCode: 0, stdout: "def5678\nfeat: awesome update\n", stderr: "")
                }
                if args.first == "describe" {
                    return ProcessResult(exitCode: 128, stdout: "", stderr: "no tags")
                }
                return ProcessResult(exitCode: 0, stdout: "", stderr: "")
            }
        )

        let status = await service.checkForUpdates()
        XCTAssertTrue(status.updateAvailable)
        XCTAssertEqual(status.commitsBehind, 3)
        XCTAssertEqual(status.currentCommit, "abc1234")
        XCTAssertEqual(status.latestCommit, "def5678")
        XCTAssertEqual(status.latestSummary, "feat: awesome update")
        XCTAssertTrue(status.signing.isStableSigned)
        XCTAssertNil(status.errorMessage)
    }

    func testApplyUpdateRefusesDirtyRepo() async throws {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("studio-dirty-\(UUID().uuidString)")
        let scripts = tmp.appendingPathComponent("scripts")
        try FileManager.default.createDirectory(at: scripts, withIntermediateDirectories: true)
        FileManager.default.createFile(atPath: scripts.appendingPathComponent("bundle_app.sh").path, contents: Data())
        defer { try? FileManager.default.removeItem(at: tmp) }

        let service = UpdateService(
            appBundlePath: "/tmp/Gemini Web Studio.app",
            repoPath: tmp.path,
            runner: { _, args, _, _ in
                if args.prefix(2) == ["status", "--porcelain"] {
                    return ProcessResult(exitCode: 0, stdout: " M README.md\n", stderr: "")
                }
                return ProcessResult(exitCode: 0, stdout: "", stderr: "")
            }
        )

        let res = await service.applyUpdate()
        XCTAssertFalse(res.ok)
        XCTAssertFalse(res.shouldRelaunch)
        XCTAssertTrue(res.message.contains("uncommitted"))
    }
}
