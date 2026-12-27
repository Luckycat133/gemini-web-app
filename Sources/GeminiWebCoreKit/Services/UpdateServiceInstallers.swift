import Foundation

extension UpdateService {
    // MARK: - Hot Update (Binary Release .zip first, Source Build fallback)

    public static func isAllowedUpdateAssetURL(_ url: URL) -> Bool {
        guard let scheme = url.scheme?.lowercased(), let host = url.host?.lowercased(), !host.isEmpty else {
            return false
        }
        if scheme == "https" {
            return true
        }
        if scheme == "http" {
            return host == "127.0.0.1" || host == "localhost" || host == "::1" || host == "[::1]"
        }
        return false
    }

    public func installReleaseBinary(
        assetURL: URL,
        assetName: String,
        checksumURL: URL?,
        versionLabel: String,
        installDestinationOverride: String? = nil,
        onProgress: ProgressHandler? = nil
    ) async -> UpdateApplyResult {
        let fm = FileManager.default
        let tmpRoot = fm.temporaryDirectory.appendingPathComponent("gemini-studio-hotupdate-\(UUID().uuidString)")
        defer { try? fm.removeItem(at: tmpRoot) }

        do {
            guard Self.isAllowedUpdateAssetURL(assetURL) else {
                return UpdateApplyResult(ok: false, message: "Refusing untrusted update asset URL scheme.")
            }
            if let checksumURL {
                guard Self.isAllowedUpdateAssetURL(checksumURL) else {
                    return UpdateApplyResult(ok: false, message: "Refusing untrusted checksum URL scheme.")
                }
            }
            try fm.createDirectory(at: tmpRoot, withIntermediateDirectories: true)
            onProgress?("Downloading \(assetName)…", 0.20)
            let (zipData, code) = try await fetcher(assetURL, 120)
            guard (200..<300).contains(code), !zipData.isEmpty else {
                return UpdateApplyResult(ok: false, message: "Download failed for \(assetName) (HTTP \(code)).")
            }

            let maxArchiveBytes = 512 * 1024 * 1024
            if zipData.count > maxArchiveBytes {
                return UpdateApplyResult(ok: false, message: "Downloaded archive exceeds maximum allowed size.")
            }

            if let checksumURL {
                onProgress?("Verifying SHA-256 digest…", 0.48)
                let (sumData, sumCode) = try await fetcher(checksumURL, 20)
                guard (200..<300).contains(sumCode),
                      sumData.count <= 1_048_576,
                      let sumText = String(data: sumData, encoding: .utf8),
                      let expected = Self.parseSHA256Sums(sumText, filename: assetName) else {
                    return UpdateApplyResult(
                        ok: false,
                        message: "Unable to fetch or parse SHA-256 checksum for \(assetName). Aborting update for safety."
                    )
                }
                guard UpdatePackageVerifier.verifySHA256(data: zipData, expectedHex: expected) else {
                    return UpdateApplyResult(
                        ok: false,
                        message: "SHA-256 verification failed for \(assetName). Aborting update for safety."
                    )
                }
            }

            onProgress?("Extracting Gemini Web Studio.app…", 0.65)
            let zipPath = tmpRoot.appendingPathComponent(assetName)
            try zipData.write(to: zipPath, options: .atomic)

            let extractDir = tmpRoot.appendingPathComponent("extracted")
            try fm.createDirectory(at: extractDir, withIntermediateDirectories: true)
            let unzip = await runner("/usr/bin/ditto", ["-xk", zipPath.path, extractDir.path], nil, 60)
            guard unzip.exitCode == 0 else {
                return UpdateApplyResult(ok: false, message: "Unzip failed: \(unzip.stderr)")
            }

            guard UpdatePackageVerifier.verifyExtractedDirectoryContainment(rootDirectory: extractDir) else {
                return UpdateApplyResult(ok: false, message: "Extracted archive contains unsafe symlinks or path traversal.")
            }

            guard let extractedApp = UpdatePackageVerifier.findAppBundle(in: extractDir) else {
                return UpdateApplyResult(ok: false, message: "Downloaded archive did not contain Gemini Web Studio.app.")
            }

            // Validate bundle identifier before replacing installed app
            guard UpdatePackageVerifier.verifyBundleIdentifier(at: extractedApp, expectedBundleID: Self.expectedBundleID) else {
                return UpdateApplyResult(ok: false, message: "Bundle identifier mismatch in downloaded update.")
            }

            _ = await runner("/usr/bin/xattr", ["-dr", "com.apple.quarantine", extractedApp.path], nil, 15)

            // Re-sign with local persistent certificate if present so macOS TCC permissions survive binary hot-updates!
            onProgress?("Checking persistent signing certificate…", 0.80)
            if let localIdentity = await detectPreferredLocalSigningIdentity() {
                onProgress?("Re-signing with \(localIdentity)…", 0.85)
                let signRes = await runner(
                    "/usr/bin/codesign",
                    ["--force", "--options", "runtime", "--timestamp=none", "--sign", localIdentity, extractedApp.path],
                    nil,
                    20
                )
                if signRes.exitCode != 0 {
                    _ = await runner("/usr/bin/codesign", ["--force", "--sign", localIdentity, extractedApp.path], nil, 20)
                }
            }

            onProgress?("Installing \(versionLabel)…", 0.94)
            let destPath = installDestinationOverride ?? resolvedInstallDestination()
            let destDir = (destPath as NSString).deletingLastPathComponent
            try fm.createDirectory(atPath: destDir, withIntermediateDirectories: true)
            let stagingPath = (destDir as NSString).appendingPathComponent(".Gemini Web Studio.staging.app")
            try? fm.removeItem(atPath: stagingPath)

            let copyRes = await runner("/usr/bin/ditto", [extractedApp.path, stagingPath], nil, 30)
            guard copyRes.exitCode == 0 else {
                return UpdateApplyResult(ok: false, message: "Staging copy failed: \(copyRes.stderr)")
            }

            let backupPath = (destDir as NSString).appendingPathComponent(".Gemini Web Studio.backup.app")
            try? fm.removeItem(atPath: backupPath)
            let hadExistingDest = fm.fileExists(atPath: destPath)
            if hadExistingDest {
                try fm.moveItem(atPath: destPath, toPath: backupPath)
            }
            do {
                try fm.moveItem(atPath: stagingPath, toPath: destPath)
                try? fm.removeItem(atPath: backupPath)
            } catch {
                if hadExistingDest {
                    try? fm.moveItem(atPath: backupPath, toPath: destPath)
                }
                throw error
            }
            onProgress?("Updated to \(versionLabel) — relaunching…", 1.0)

            return UpdateApplyResult(
                ok: true,
                message: "Hot-updated to \(versionLabel). Relaunching Gemini Web Studio…",
                shouldRelaunch: true
            )
        } catch {
            return UpdateApplyResult(ok: false, message: "Hot-update error: \(error.localizedDescription)")
        }
    }

    public func rebuildFromSource() async -> UpdateApplyResult {
        var targetRepo: String?
        if let local = resolveRepoPath() {
            let probe = await runner("/usr/bin/git", ["status", "--porcelain"], local, 8)
            if probe.exitCode == 0 {
                let branchRes = await runner("/usr/bin/git", ["rev-parse", "--abbrev-ref", "HEAD"], local, 8)
                let branch = branchRes.exitCode == 0
                    ? branchRes.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
                    : ""
                if !branch.isEmpty && branch != "main" {
                    // Preserve developer's non-main branch; use isolated mirror instead.
                } else {
                    if !probe.stdout.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        return UpdateApplyResult(
                            ok: false,
                            message: "Local repo at \(local) has uncommitted changes. Commit or stash them before updating."
                        )
                    }
                    targetRepo = local
                }
            }
        }

        if targetRepo == nil {
            let managed = Self.managedCacheRepoPath
            let fm = FileManager.default
            if !fm.fileExists(atPath: (managed as NSString).appendingPathComponent(".git")) {
                let parent = (managed as NSString).deletingLastPathComponent
                try? fm.createDirectory(atPath: parent, withIntermediateDirectories: true)
                let cloneRes = await runner("/usr/bin/git", ["clone", "--branch", "main", "--single-branch", remoteRepoURL(), managed], nil, 60)
                if cloneRes.exitCode != 0 {
                    let err = cloneRes.stderr.trimmingCharacters(in: .whitespacesAndNewlines)
                    return UpdateApplyResult(ok: false, message: "git clone failed: \(err.isEmpty ? "exit \(cloneRes.exitCode)" : err)")
                }
            }
            targetRepo = managed
        }

        guard let repo = targetRepo else {
            return UpdateApplyResult(ok: false, message: "Source repository not available.")
        }

        let pullRes = await runner("/usr/bin/git", ["pull", "--ff-only", "origin", "main"], repo, 30)
        if pullRes.exitCode != 0 {
            let err = pullRes.stderr.trimmingCharacters(in: .whitespacesAndNewlines)
            return UpdateApplyResult(ok: false, message: "git pull --ff-only failed: \(err.isEmpty ? "exit \(pullRes.exitCode)" : err)")
        }

        let bundleScript = (repo as NSString).appendingPathComponent("scripts/bundle_app.sh")
        let buildRes = await runner("/bin/bash", [bundleScript, "--install"], repo, 300)
        if buildRes.exitCode != 0 {
            let err = buildRes.stderr.trimmingCharacters(in: .whitespacesAndNewlines)
            let out = buildRes.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
            let detail = !err.isEmpty ? err : String(out.suffix(300))
            return UpdateApplyResult(ok: false, message: "Rebuild/install failed: \(detail)")
        }

        return UpdateApplyResult(
            ok: true,
            message: "Rebuilt and installed ~/Applications/Gemini Web Studio.app. Relaunching…",
            shouldRelaunch: true
        )
    }

}
