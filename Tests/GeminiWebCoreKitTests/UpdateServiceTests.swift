import Foundation
import Testing
@testable import GeminiWebCoreKit

struct UpdateServiceTests {
    @Test
    func semverReleaseJSONChecksumsSigningAndSpecs() {
        #expect(UpdateService.compareSemver("0.2.0", "0.1.9") == 1 && UpdateService.compareSemver("v0.10.0", "v0.2.0") == 1)
        #expect(UpdateService.compareSemver("v0.2.0", "0.2.0") == 0 && UpdateService.compareSemver("0.1.0", "0.2.0") == -1)

        let relJSON = Data(#"{"tag_name":"v0.2.0","name":"Gemini Web Studio v0.2.0","body":"notes","html_url":"https://github.com/Luckycat133/gemini-web-app/releases/tag/v0.2.0","assets":[{"name":"GeminiWebStudio-v0.2.0-macos-arm64.zip","browser_download_url":"https://example.com/a.zip","size":4512345},{"name":"SHA256SUMS.txt","browser_download_url":"https://example.com/SHA256SUMS.txt","size":128}]}"#.utf8)
        let parsed = UpdateService.parseGitHubReleaseJSON(relJSON)
        #expect(parsed?.tagName == "v0.2.0" && parsed?.zipAssetSize == 4512345 && parsed?.checksumURL != nil)

        let digest = UpdateService.sha256Hex(of: Data("hello release".utf8))
        let sums = "0000000000000000000000000000000000000000000000000000000000000000  other.dmg\n\(digest)  app.zip\n"
        #expect(UpdateService.parseSHA256Sums(sums, filename: "app.zip") == digest && UpdateService.parseSHA256Sums(sums, filename: "missing.zip") == nil)

        let devID = UpdateService.parseCodeSigning(dvOutput: "Authority=Developer ID Application: OpenAI OpCo, LLC (2DC432GLL2)\n", drOutput: "designated => identifier \"com.openai.codex\" and certificate leaf[subject.OU] = \"2DC432GLL2\"")
        #expect(devID.isStableSigned && devID.authority.contains("Developer ID"))
        let adhoc = UpdateService.parseCodeSigning(dvOutput: "Signature=adhoc\n", drOutput: "# designated => cdhash H\"8d2316\"")
        #expect(!adhoc.isStableSigned && adhoc.authority.lowercased().contains("ad-hoc"))

        #expect(ModuleManager.cliPackageSpec(for: .api).contains("gemini-web-gateway") && ModuleManager.cliPackageSpec(for: .mcp).contains("gemini-web-mcp") && ModuleManager.cliPackageSpec(for: .approve).contains("gemini-auto-approver"))
        #expect(PermissionGuideKind.accessibility.settingsURLString.contains("Privacy_Accessibility") && PermissionGuideKind.fullDiskAccess.settingsURLString.contains("Privacy_AllFiles") && PermissionGuideKind.automation.settingsURLString.contains("Privacy_Automation"))
    }

    @Test
    func checkForUpdatesReleaseGitFallbackDirtyRepoAndSHA256Mismatch() async throws {
        let signRunner: UpdateService.CommandRunner = { exe, args, _, _ in
            if exe.hasSuffix("codesign") && args.first == "-dv" { return ProcessResult(exitCode: 0, stdout: "", stderr: "Authority=Gemini Web Studio Local Signing\n") }
            if exe.hasSuffix("codesign") && args.first == "-dr" { return ProcessResult(exitCode: 0, stdout: "designated => identifier \"com.gemini-web-mcp.studio\" and certificate leaf[subject.CN] = \"Gemini Web Studio Local Signing\"\n", stderr: "") }
            if args.prefix(2) == ["rev-parse", "--short"] { return ProcessResult(exitCode: 0, stdout: "abc1234\n", stderr: "") }
            if args.prefix(2) == ["status", "--porcelain"] { return ProcessResult(exitCode: 0, stdout: "", stderr: "") }
            if args.first == "fetch" { return ProcessResult(exitCode: 0, stdout: "", stderr: "") }
            if args.first == "rev-list" { return ProcessResult(exitCode: 0, stdout: "3\n", stderr: "") }
            if args.first == "log" { return ProcessResult(exitCode: 0, stdout: "def5678\nfeat: awesome update\n", stderr: "") }
            return ProcessResult(exitCode: 128, stdout: "", stderr: "")
        }

        // Release binary preferred
        let relSvc = UpdateService(appBundlePath: "/tmp/Gemini Web Studio.app", repoPath: nil, runner: signRunner) { _, _ in
            (Data(#"{"tag_name":"v9.9.9","name":"Studio v9.9.9","body":"fast","assets":[{"name":"GeminiWebStudio-v9.9.9-macos-arm64.zip","browser_download_url":"https://example.com/studio.zip","size":2048000}]}"#.utf8), 200)
        }
        let relStatus = await relSvc.checkForUpdates()
        #expect(relStatus.updateAvailable && relStatus.canHotUpdateBinary && relStatus.latestTag == "v9.9.9" && relStatus.signing.isStableSigned)

        // Git commit fallback when no release published
        let tmp = try TestHelpers.makeTempDir("studio-upd")
        defer { try? FileManager.default.removeItem(at: tmp) }
        try FileManager.default.createDirectory(at: tmp.appendingPathComponent("scripts"), withIntermediateDirectories: true)
        FileManager.default.createFile(atPath: tmp.appendingPathComponent("scripts/bundle_app.sh").path, contents: Data())

        let gitStatus = await UpdateService(appBundlePath: "/tmp/Gemini Web Studio.app", repoPath: tmp.path, runner: signRunner, fetcher: { _, _ in (Data(), 404) }).checkForUpdates()
        #expect(gitStatus.updateAvailable && gitStatus.commitsBehind == 3 && gitStatus.currentCommit == "abc1234" && gitStatus.latestCommit == "def5678" && gitStatus.errorMessage == nil)

        // Dirty repo refused in source rebuild mode
        let dirtySvc = UpdateService(appBundlePath: "/tmp/Gemini Web Studio.app", repoPath: tmp.path, runner: { _, args, _, _ in
            if args.prefix(2) == ["status", "--porcelain"] { return ProcessResult(exitCode: 0, stdout: " M README.md\n", stderr: "") }
            if args.prefix(2) == ["rev-parse", "--abbrev-ref"] { return ProcessResult(exitCode: 0, stdout: "main\n", stderr: "") }
            return ProcessResult(exitCode: 0, stdout: "", stderr: "")
        }, fetcher: { _, _ in (Data(), 404) })
        let dirtyRes = await dirtySvc.applyUpdate(preferReleaseBinary: false)
        #expect(!dirtyRes.ok && !dirtyRes.shouldRelaunch && dirtyRes.message.contains("uncommitted"))

        // SHA-256 mismatch aborts hot update
        let badSvc = UpdateService(appBundlePath: "/tmp/Gemini Web Studio.app", fetcher: { url, _ in
            url.lastPathComponent.contains("SHA256")
                ? (Data("0000000000000000000000000000000000000000000000000000000000000000  app.zip\n".utf8), 200)
                : (Data("not-a-zip".utf8), 200)
        })
        let badRes = await badSvc.installReleaseBinary(assetURL: URL(string: "https://example.com/app.zip")!, assetName: "app.zip", checksumURL: URL(string: "https://example.com/SHA256SUMS.txt")!, versionLabel: "v0.2.0")
        #expect(!badRes.ok && badRes.message.contains("SHA-256"))
    }

    @Test
    func packageVerifierContainmentPathsURLsAndInstallDestination() throws {
        let dir = try TestHelpers.makeTempDir("gwa-verifier")
        defer { try? FileManager.default.removeItem(at: dir) }

        #expect(UpdatePackageVerifier.isSafeArchiveEntryPath("Gemini Web Studio.app/Contents/Info.plist"))
        for bad in ["../outside.app", "/etc/passwd", "foo\\bar"] { #expect(!UpdatePackageVerifier.isSafeArchiveEntryPath(bad)) }

        let payload = Data("hello-update".utf8)
        let hex = UpdatePackageVerifier.sha256Hex(of: payload)
        #expect(UpdatePackageVerifier.verifySHA256(data: payload, expectedHex: hex.uppercased()))
        #expect(!UpdatePackageVerifier.verifySHA256(data: payload, expectedHex: String(repeating: "0", count: 64)))
        #expect(!UpdatePackageVerifier.verifySHA256(data: payload, expectedHex: "short"))

        let safeDir = dir.appendingPathComponent("safe-extract")
        try FileManager.default.createDirectory(at: safeDir, withIntermediateDirectories: true)
        try "ok".write(to: safeDir.appendingPathComponent("file.txt"), atomically: true, encoding: .utf8)
        #expect(UpdatePackageVerifier.verifyExtractedDirectoryContainment(rootDirectory: safeDir))

        let escapeLink = safeDir.appendingPathComponent("escape")
        try FileManager.default.createSymbolicLink(at: escapeLink, withDestinationURL: URL(fileURLWithPath: "/etc/passwd"))
        #expect(!UpdatePackageVerifier.verifyExtractedDirectoryContainment(rootDirectory: safeDir))
        try FileManager.default.removeItem(at: escapeLink)

        try FileManager.default.createSymbolicLink(atPath: safeDir.appendingPathComponent("dangling").path, withDestinationPath: "../../nonexistent")
        #expect(!UpdatePackageVerifier.verifyExtractedDirectoryContainment(rootDirectory: safeDir))

        #expect(UpdateService.isAllowedUpdateAssetURL(URL(string: "https://github.com/example/app.zip")!))
        #expect(UpdateService.isAllowedUpdateAssetURL(URL(string: "http://127.0.0.1:8080/app.zip")!))
        #expect(!UpdateService.isAllowedUpdateAssetURL(URL(string: "http://example.com/app.zip")!))
        #expect(UpdateService(appBundlePath: "/Applications/Gemini Web Studio.app").resolvedInstallDestination() == "/Applications/Gemini Web Studio.app")
        #expect(UpdateService(appBundlePath: "/tmp/Gemini Web Studio.app").resolvedInstallDestination() == "\(NSHomeDirectory())/Applications/Gemini Web Studio.app")

        let nestedApp = dir.appendingPathComponent("nested/Gemini Web Studio.app", isDirectory: true)
        try FileManager.default.createDirectory(at: nestedApp, withIntermediateDirectories: true)
        #expect(UpdatePackageVerifier.findAppBundle(in: dir)?.resolvingSymlinksInPath().path == nestedApp.resolvingSymlinksInPath().path)
        #expect(!UpdatePackageVerifier.verifyBundleIdentifier(at: nestedApp, expectedBundleID: "com.gemini-web-mcp.studio"))
    }
}
