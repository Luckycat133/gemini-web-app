import Foundation

public final class UpdateService: Sendable {
    public typealias CommandRunner = @Sendable (String, [String], String?, TimeInterval) async -> ProcessResult
    public typealias DataFetcher = @Sendable (URL, TimeInterval) async throws -> (Data, Int)
    public typealias ProgressHandler = @Sendable (String, Double?) -> Void

    public static let githubRepoSlug = "Luckycat133/gemini-web-app"
    public static let expectedBundleID = "com.gemini-web-mcp.studio"
    public static var managedCacheRepoPath: String { "\(NSHomeDirectory())/.local/share/gemini-web-studio/src" }

    let appBundlePath: String
    let explicitRepoPath: String?
    let explicitCurrentVersion: String?
    let runner: CommandRunner
    let fetcher: DataFetcher

    public init(
        appBundlePath: String = Bundle.main.bundlePath, repoPath: String? = nil, currentVersion: String? = nil,
        runner: CommandRunner? = nil, fetcher: DataFetcher? = nil
    ) {
        self.appBundlePath = appBundlePath
        self.explicitRepoPath = repoPath
        self.explicitCurrentVersion = currentVersion
        self.runner = runner ?? Self.defaultRunner
        self.fetcher = fetcher ?? Self.defaultFetcher
    }

    public static func defaultFetcher(url: URL, timeout: TimeInterval) async throws -> (Data, Int) {
        var req = URLRequest(url: url, timeoutInterval: timeout)
        req.setValue(url.host == "api.github.com" ? "application/vnd.github+json" : "*/*", forHTTPHeaderField: "Accept")
        let ver = (Bundle.main.bundleIdentifier == Self.expectedBundleID ? (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String) : nil) ?? "0.5.5"
        req.setValue("GeminiWebStudio/\(ver)", forHTTPHeaderField: "User-Agent")
        let (data, resp) = try await URLSession.shared.data(for: req)
        return (data, (resp as? HTTPURLResponse)?.statusCode ?? 0)
    }

    public static func defaultRunner(executable: String, arguments: [String], workingDirectory: String?, timeoutSeconds: TimeInterval) async -> ProcessResult {
        let exec = await BoundedProcessRunner.run(
            executable: executable, arguments: arguments, workingDirectory: workingDirectory,
            environment: BoundedProcessRunner.defaultAugmentedEnvironment(extra: ["GIT_TERMINAL_PROMPT": "0"]),
            timeoutSeconds: max(1.0, timeoutSeconds), killGraceSeconds: 2.0, launchFailureExitCode: 127, timeoutExitCode: 124
        )
        return ProcessResult(exitCode: exec.exitCode, stdout: exec.stdout, stderr: exec.stderr)
    }

    public static func compareSemver(_ lhs: String, _ rhs: String) -> Int { UpdatePackageVerifier.compareSemver(lhs, rhs) }
    public static func parseGitHubReleaseJSON(_ data: Data) -> ParsedGitHubRelease? { UpdatePackageVerifier.parseGitHubReleaseJSON(data) }
    public static func parseSHA256Sums(_ text: String, filename: String) -> String? { UpdatePackageVerifier.parseSHA256Sums(text, filename: filename) }
    public static func sha256Hex(of data: Data) -> String { UpdatePackageVerifier.sha256Hex(of: data) }
    public static func parseCodeSigning(dvOutput: String, drOutput: String) -> CodeSigningStatus { UpdatePackageVerifier.parseCodeSigning(dvOutput: dvOutput, drOutput: drOutput) }

    public func resolveRepoPath() -> String? {
        let home = NSHomeDirectory()
        let plistPath = Bundle.main.object(forInfoDictionaryKey: "StudioSourceRepoPath") as? String
        return [explicitRepoPath, plistPath, "\(home)/Documents/DevProjects/gemini-web-app", "\(home)/DevProjects/gemini-web-app", "\(home)/gemini-web-app"]
            .compactMap { $0 }.filter { !$0.isEmpty }
            .first { FileManager.default.fileExists(atPath: ($0 as NSString).appendingPathComponent("scripts/bundle_app.sh")) }
    }

    func remoteRepoURL() -> String {
        (Bundle.main.object(forInfoDictionaryKey: "StudioRemoteURL") as? String)?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
            ?? "https://github.com/\(Self.githubRepoSlug).git"
    }

    public func inspectSigning() async -> CodeSigningStatus {
        guard appBundlePath.hasSuffix(".app") else { return CodeSigningStatus(isStableSigned: false, authority: "Debug binary (not .app bundle)") }
        async let dv = runner("/usr/bin/codesign", ["-dv", "--verbose=2", appBundlePath], nil, 8)
        async let dr = runner("/usr/bin/codesign", ["-dr", "-", appBundlePath], nil, 8)
        let (dvRes, drRes) = await (dv, dr)
        return Self.parseCodeSigning(dvOutput: dvRes.stderr + "\n" + dvRes.stdout, drOutput: drRes.stdout + "\n" + drRes.stderr)
    }

    func detectPreferredLocalSigningIdentity() async -> String? {
        let res = await runner("/usr/bin/security", ["find-identity", "-v", "-p", "codesigning"], nil, 8)
        guard res.exitCode == 0 else { return nil }
        if res.stdout.contains("\"Gemini Web Studio Local Signing\"") { return "Gemini Web Studio Local Signing" }
        for prefix in ["Developer ID Application:", "Apple Development:"] {
            for line in res.stdout.split(whereSeparator: \.isNewline) {
                let s = String(line)
                if let r = s.range(of: "\"\(prefix)") {
                    let rest = s[r.lowerBound...].dropFirst()
                    if let endQuote = rest.firstIndex(of: "\"") { return String(rest[..<endQuote]) }
                }
            }
        }
        return nil
    }

    private func fetchLatestGitHubRelease() async -> ParsedGitHubRelease? {
        guard let url = URL(string: "https://api.github.com/repos/\(Self.githubRepoSlug)/releases/latest"),
              let (data, code) = try? await fetcher(url, 12), (200..<300).contains(code) else { return nil }
        return Self.parseGitHubReleaseJSON(data)
    }

    private func fetchLatestMainCommit() async -> (sha: String, summary: String?)? {
        guard let url = URL(string: "https://api.github.com/repos/\(Self.githubRepoSlug)/commits/main"),
              let (data, code) = try? await fetcher(url, 10), (200..<300).contains(code),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let sha = json["sha"] as? String else { return nil }
        let msg = ((json["commit"] as? [String: Any])?["message"] as? String) ?? ""
        return (String(sha.prefix(7)), msg.split(whereSeparator: \.isNewline).first.map(String.init))
    }

    public func checkForUpdates() async -> AppUpdateStatus {
        let version = explicitCurrentVersion?.nilIfEmpty
            ?? (Bundle.main.bundleIdentifier == Self.expectedBundleID ? (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String)?.nilIfEmpty : nil)
            ?? "0.5.5"
        let signing = await inspectSigning()
        let repo = resolveRepoPath()
        var currentCommit = (Bundle.main.object(forInfoDictionaryKey: "StudioBuildCommit") as? String)?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
        var isDirty = false, localBehind = 0, localLatestCommit: String?, localLatestSummary: String?, localTag: String?

        if let repo {
            let headRes = await runner("/usr/bin/git", ["rev-parse", "--short", "HEAD"], repo, 8)
            if headRes.exitCode == 0 {
                if let p = headRes.stdout.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty { currentCommit = p }
                let statusRes = await runner("/usr/bin/git", ["status", "--porcelain"], repo, 8)
                isDirty = statusRes.exitCode == 0 && !statusRes.stdout.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                if await runner("/usr/bin/git", ["fetch", "--quiet", "origin", "main"], repo, 18).exitCode == 0 {
                    localBehind = Int((await runner("/usr/bin/git", ["rev-list", "--count", "HEAD..origin/main"], repo, 8)).stdout.trimmingCharacters(in: .whitespacesAndNewlines)) ?? 0
                    let lines = (await runner("/usr/bin/git", ["log", "-1", "--format=%h%n%s", "origin/main"], repo, 8)).stdout.split(whereSeparator: \.isNewline).map(String.init)
                    localLatestCommit = lines.first
                    localLatestSummary = lines.count > 1 ? lines[1] : nil
                    let tagRes = await runner("/usr/bin/git", ["describe", "--tags", "--abbrev=0", "origin/main"], repo, 8)
                    if tagRes.exitCode == 0 { localTag = tagRes.stdout.trimmingCharacters(in: .whitespacesAndNewlines) }
                }
            }
        }

        if let rel = await fetchLatestGitHubRelease() {
            return AppUpdateStatus(
                currentVersion: version, currentCommit: currentCommit, latestVersion: rel.version, latestCommit: localLatestCommit,
                latestSummary: rel.title, latestTag: rel.tagName, releaseNotes: rel.notes.nilIfEmpty, releaseAssetName: rel.zipAssetName,
                releaseAssetURL: rel.zipAssetURL, releaseAssetSize: rel.zipAssetSize, releaseChecksumURL: rel.checksumURL,
                releasePageURL: rel.htmlURL, commitsBehind: localBehind, updateAvailable: Self.compareSemver(rel.version, version) > 0,
                repoPath: repo ?? Self.managedCacheRepoPath, repoDirty: isDirty, signing: signing
            )
        }
        if let localLatestCommit {
            return AppUpdateStatus(
                currentVersion: version, currentCommit: currentCommit, latestVersion: version, latestCommit: localLatestCommit,
                latestSummary: localLatestSummary, latestTag: localTag, commitsBehind: localBehind, updateAvailable: localBehind > 0,
                repoPath: repo, repoDirty: isDirty, signing: signing
            )
        }
        if let remoteMain = await fetchLatestMainCommit() {
            let behind = currentCommit.map { !$0.isEmpty && !remoteMain.sha.hasPrefix($0) && $0 != remoteMain.sha } ?? false
            return AppUpdateStatus(
                currentVersion: version, currentCommit: currentCommit, latestVersion: version, latestCommit: remoteMain.sha,
                latestSummary: remoteMain.summary, commitsBehind: behind ? 1 : 0, updateAvailable: behind,
                repoPath: repo ?? Self.managedCacheRepoPath, repoDirty: isDirty, signing: signing
            )
        }
        return AppUpdateStatus(currentVersion: version, currentCommit: currentCommit, repoPath: repo, repoDirty: isDirty, signing: signing, errorMessage: "Unable to reach GitHub Releases or origin/main (offline?).")
    }

    public func applyUpdate(preferReleaseBinary: Bool = true, cachedStatus: AppUpdateStatus? = nil, onProgress: ProgressHandler? = nil) async -> UpdateApplyResult {
        if preferReleaseBinary {
            onProgress?("Checking latest GitHub Release…", 0.08)
            let status = (cachedStatus?.releaseAssetURL != nil) ? cachedStatus! : await checkForUpdates()
            if let assetURLStr = status.releaseAssetURL, let assetURL = URL(string: assetURLStr) {
                return await installReleaseBinary(
                    assetURL: assetURL, assetName: status.releaseAssetName ?? "GeminiWebStudio.zip",
                    checksumURL: status.releaseChecksumURL.flatMap(URL.init(string:)),
                    versionLabel: status.latestTag ?? status.latestVersion ?? "latest", onProgress: onProgress
                )
            }
        }
        onProgress?("Rebuilding from source…", 0.25)
        return await rebuildFromSource()
    }

    public func resolvedInstallDestination() -> String {
        let userApps = "\(NSHomeDirectory())/Applications/Gemini Web Studio.app"
        if appBundlePath.hasSuffix(".app"),
           (appBundlePath.hasPrefix("/Applications/") || appBundlePath.hasPrefix("\(NSHomeDirectory())/Applications/")),
           FileManager.default.isWritableFile(atPath: (appBundlePath as NSString).deletingLastPathComponent) {
            return appBundlePath
        }
        return userApps
    }

    public static func scheduleRelaunchAndTerminate(appPath: String = "\(NSHomeDirectory())/Applications/Gemini Web Studio.app") {
        let helper = Process()
        helper.executableURL = URL(fileURLWithPath: "/bin/sh")
        helper.arguments = ["-c", "sleep 0.7; open \"$1\"", "_", appPath]
        try? helper.run()
    }
}

private extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}
