import Foundation
@testable import GeminiWebCoreKit
import XCTest

final class UpdateServiceTests: XCTestCase {
    func testCompareSemverOrdersVersionsNumerically() {
        XCTAssertEqual(UpdateService.compareSemver("0.2.0", "0.1.9"), 1)
        XCTAssertEqual(UpdateService.compareSemver("v0.10.0", "v0.2.0"), 1)
        XCTAssertEqual(UpdateService.compareSemver("v0.2.0", "0.2.0"), 0)
        XCTAssertEqual(UpdateService.compareSemver("0.1.0", "0.2.0"), -1)
    }

    func testParseGitHubReleaseExtractsZipAndChecksumAssets() {
        let json = """
        {
          "tag_name": "v0.2.0",
          "name": "Gemini Web Studio v0.2.0",
          "body": "Google Gemini redesign + hot updates",
          "html_url": "https://github.com/Luckycat133/gemini-web-app/releases/tag/v0.2.0",
          "assets": [
            {
              "name": "GeminiWebStudio-v0.2.0-macos-arm64.zip",
              "browser_download_url": "https://github.com/Luckycat133/gemini-web-app/releases/download/v0.2.0/GeminiWebStudio-v0.2.0-macos-arm64.zip",
              "size": 4512345
            },
            {
              "name": "SHA256SUMS.txt",
              "browser_download_url": "https://github.com/Luckycat133/gemini-web-app/releases/download/v0.2.0/SHA256SUMS.txt",
              "size": 128
            }
          ]
        }
        """.data(using: .utf8)!

        let parsed = UpdateService.parseGitHubReleaseJSON(json)
        XCTAssertEqual(parsed?.tagName, "v0.2.0")
        XCTAssertEqual(parsed?.version, "0.2.0")
        XCTAssertEqual(parsed?.zipAssetName, "GeminiWebStudio-v0.2.0-macos-arm64.zip")
        XCTAssertEqual(parsed?.zipAssetSize, 4512345)
        XCTAssertNotNil(parsed?.checksumURL)
    }

    func testParseSHA256SumsMatchesExactFilename() {
        let sample = Data("hello release".utf8)
        let digest = UpdateService.sha256Hex(of: sample)
        let sums = """
        0000000000000000000000000000000000000000000000000000000000000000  other.dmg
        \(digest)  GeminiWebStudio-v0.2.0-macos-arm64.zip
        """
        XCTAssertEqual(
            UpdateService.parseSHA256Sums(sums, filename: "GeminiWebStudio-v0.2.0-macos-arm64.zip"),
            digest
        )
        XCTAssertNil(UpdateService.parseSHA256Sums(sums, filename: "missing.zip"))
    }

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

    func testCheckForUpdatesPrefersGitHubReleaseBinaryWhenNewer() async throws {
        let releaseJSON = """
        {
          "tag_name": "v9.9.9",
          "name": "Studio v9.9.9",
          "body": "Faster hot update",
          "html_url": "https://github.com/Luckycat133/gemini-web-app/releases/tag/v9.9.9",
          "assets": [
            {
              "name": "GeminiWebStudio-v9.9.9-macos-arm64.zip",
              "browser_download_url": "https://example.com/studio.zip",
              "size": 2048000
            }
          ]
        }
        """.data(using: .utf8)!

        let service = UpdateService(
            appBundlePath: "/tmp/Gemini Web Studio.app",
            repoPath: nil,
            runner: { exe, args, _, _ in
                if exe.hasSuffix("codesign") && args.first == "-dv" {
                    return ProcessResult(exitCode: 0, stdout: "", stderr: "Authority=Gemini Web Studio Local Signing\n")
                }
                if exe.hasSuffix("codesign") && args.first == "-dr" {
                    return ProcessResult(exitCode: 0, stdout: "designated => identifier \"com.gemini-web-mcp.studio\" and certificate leaf[subject.CN] = \"Gemini Web Studio Local Signing\"\n", stderr: "")
                }
                return ProcessResult(exitCode: 1, stdout: "", stderr: "")
            },
            fetcher: { _, _ in
                (releaseJSON, 200)
            }
        )

        let status = await service.checkForUpdates()
        XCTAssertTrue(status.updateAvailable)
        XCTAssertTrue(status.canHotUpdateBinary)
        XCTAssertEqual(status.latestTag, "v9.9.9")
        XCTAssertEqual(status.latestVersion, "9.9.9")
        XCTAssertEqual(status.releaseAssetURL, "https://example.com/studio.zip")
        XCTAssertTrue(status.signing.isStableSigned)
    }

    func testCheckForUpdatesFallsBackToGitCommitsWhenNoReleasePublished() async throws {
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
                return ProcessResult(exitCode: 128, stdout: "", stderr: "")
            },
            fetcher: { _, _ in
                (Data(), 404)
            }
        )

        let status = await service.checkForUpdates()
        XCTAssertTrue(status.updateAvailable)
        XCTAssertEqual(status.commitsBehind, 3)
        XCTAssertEqual(status.currentCommit, "abc1234")
        XCTAssertEqual(status.latestCommit, "def5678")
        XCTAssertEqual(status.latestSummary, "feat: awesome update")
        XCTAssertNil(status.errorMessage)
    }

    func testApplyUpdateRefusesDirtyRepoInSourceMode() async throws {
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
                if args.prefix(2) == ["rev-parse", "--abbrev-ref"] {
                    return ProcessResult(exitCode: 0, stdout: "main\n", stderr: "")
                }
                return ProcessResult(exitCode: 0, stdout: "", stderr: "")
            },
            fetcher: { _, _ in (Data(), 404) }
        )

        let res = await service.applyUpdate(preferReleaseBinary: false)
        XCTAssertFalse(res.ok)
        XCTAssertFalse(res.shouldRelaunch)
        XCTAssertTrue(res.message.contains("uncommitted"))
    }

    func testInstallReleaseBinaryRejectsSHA256Mismatch() async throws {
        let fakeZip = Data("not-a-real-zip".utf8)
        let badSums = Data("0000000000000000000000000000000000000000000000000000000000000000  GeminiWebStudio-v0.2.0-macos-arm64.zip\n".utf8)
        let service = UpdateService(
            appBundlePath: "/tmp/Gemini Web Studio.app",
            fetcher: { url, _ in
                if url.lastPathComponent.contains("SHA256") {
                    return (badSums, 200)
                }
                return (fakeZip, 200)
            }
        )

        let res = await service.installReleaseBinary(
            assetURL: URL(string: "https://example.com/GeminiWebStudio-v0.2.0-macos-arm64.zip")!,
            assetName: "GeminiWebStudio-v0.2.0-macos-arm64.zip",
            checksumURL: URL(string: "https://example.com/SHA256SUMS.txt")!,
            versionLabel: "v0.2.0"
        )
        XCTAssertFalse(res.ok)
        XCTAssertTrue(res.message.contains("SHA-256"))
    }

    func testCLIInstallSpecsMapAllModules() {
        XCTAssertTrue(ModuleManager.cliPackageSpec(for: .api).contains("gemini-web-gateway"))
        XCTAssertTrue(ModuleManager.cliPackageSpec(for: .mcp).contains("gemini-web-mcp"))
        XCTAssertTrue(ModuleManager.cliPackageSpec(for: .approve).contains("gemini-auto-approver"))
    }

    func testPermissionGuideKindDeepLinks() {
        XCTAssertTrue(PermissionGuideKind.accessibility.settingsURLString.contains("Privacy_Accessibility"))
        XCTAssertTrue(PermissionGuideKind.fullDiskAccess.settingsURLString.contains("Privacy_AllFiles"))
        XCTAssertTrue(PermissionGuideKind.automation.settingsURLString.contains("Privacy_Automation"))
    }

    func testPackageVerifierPathTraversalAndSHA256() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("gwa-update-verifier-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        XCTAssertTrue(UpdatePackageVerifier.isSafeArchiveEntryPath("Gemini Web Studio.app/Contents/Info.plist"))
        XCTAssertFalse(UpdatePackageVerifier.isSafeArchiveEntryPath("../outside.app"))
        XCTAssertFalse(UpdatePackageVerifier.isSafeArchiveEntryPath("/etc/passwd"))
        XCTAssertFalse(UpdatePackageVerifier.isSafeArchiveEntryPath("foo\\bar"))

        let payload = Data("hello-update".utf8)
        let hex = UpdatePackageVerifier.sha256Hex(of: payload)
        XCTAssertTrue(UpdatePackageVerifier.verifySHA256(data: payload, expectedHex: hex.uppercased()))
        XCTAssertFalse(UpdatePackageVerifier.verifySHA256(data: payload, expectedHex: String(repeating: "0", count: 64)))
        XCTAssertFalse(UpdatePackageVerifier.verifySHA256(data: payload, expectedHex: "short"))

        let safeDir = tempDir.appendingPathComponent("safe-extract")
        try? FileManager.default.createDirectory(at: safeDir, withIntermediateDirectories: true)
        try? "ok".write(to: safeDir.appendingPathComponent("file.txt"), atomically: true, encoding: .utf8)
        XCTAssertTrue(UpdatePackageVerifier.verifyExtractedDirectoryContainment(rootDirectory: safeDir))

        let escapeLink = safeDir.appendingPathComponent("escape")
        try? FileManager.default.createSymbolicLink(at: escapeLink, withDestinationURL: URL(fileURLWithPath: "/etc/passwd"))
        XCTAssertFalse(UpdatePackageVerifier.verifyExtractedDirectoryContainment(rootDirectory: safeDir))
        try? FileManager.default.removeItem(at: escapeLink)

        let danglingLink = safeDir.appendingPathComponent("dangling-escape")
        try? FileManager.default.createSymbolicLink(atPath: danglingLink.path, withDestinationPath: "../../nonexistent-escape-target")
        XCTAssertFalse(UpdatePackageVerifier.verifyExtractedDirectoryContainment(rootDirectory: safeDir))

        XCTAssertTrue(UpdateService.isAllowedUpdateAssetURL(URL(string: "https://github.com/example/app.zip")!))
        XCTAssertTrue(UpdateService.isAllowedUpdateAssetURL(URL(string: "http://127.0.0.1:8080/app.zip")!))
        XCTAssertFalse(UpdateService.isAllowedUpdateAssetURL(URL(string: "http://example.com/app.zip")!))
    }
}

    func testResolvedInstallDestinationAndVerifierHelpers() {
        let appService = UpdateService(appBundlePath: "/Applications/Gemini Web Studio.app")
        XCTAssertEqual(appService.resolvedInstallDestination(), "/Applications/Gemini Web Studio.app")

        let tempService = UpdateService(appBundlePath: "/tmp/Gemini Web Studio.app")
        XCTAssertEqual(
            tempService.resolvedInstallDestination(),
            "\(NSHomeDirectory())/Applications/Gemini Web Studio.app"
        )

        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent("gwa-bundle-\(UUID().uuidString)", isDirectory: true)
        let nestedApp = dir.appendingPathComponent("nested/Gemini Web Studio.app", isDirectory: true)
        try? fm.createDirectory(at: nestedApp, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: dir) }

        XCTAssertEqual(
            UpdatePackageVerifier.findAppBundle(in: dir, fileManager: fm)?.path,
            nestedApp.path
        )
        XCTAssertTrue(UpdatePackageVerifier.verifyBundleIdentifier(at: nestedApp, expectedBundleID: ""))
        XCTAssertFalse(UpdatePackageVerifier.verifyBundleIdentifier(at: nestedApp, expectedBundleID: "com.gemini-web-mcp.studio"))
    }
