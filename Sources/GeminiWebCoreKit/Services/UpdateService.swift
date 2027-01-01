import Foundation

public final class UpdateService: Sendable {
    public typealias CommandRunner = @Sendable (String, [String], String?, TimeInterval) async -> ProcessResult
    public typealias DataFetcher = @Sendable (URL, TimeInterval) async throws -> (Data, Int)
    public typealias ProgressHandler = @Sendable (String, Double?) -> Void

    public static let githubRepoSlug = "Luckycat133/gemini-web-app"
    public static let expectedBundleID = "com.gemini-web-mcp.studio"

    let appBundlePath: String
    let explicitRepoPath: String?
    let explicitCurrentVersion: String?
    let runner: CommandRunner
    let fetcher: DataFetcher

    public init(
        appBundlePath: String = Bundle.main.bundlePath,
        repoPath: String? = nil,
        currentVersion: String? = nil,
        runner: CommandRunner? = nil,
        fetcher: DataFetcher? = nil
    ) {
        self.appBundlePath = appBundlePath
        self.explicitRepoPath = repoPath
        self.explicitCurrentVersion = currentVersion
        self.runner = runner ?? Self.defaultRunner
        self.fetcher = fetcher ?? Self.defaultFetcher
    }

    public static func defaultFetcher(url: URL, timeout: TimeInterval) async throws -> (Data, Int) {
        var req = URLRequest(url: url, timeoutInterval: timeout)
        if url.host == "api.github.com" {
            req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        } else {
            req.setValue("*/*", forHTTPHeaderField: "Accept")
        }
        let studioVersion = (Bundle.main.bundleIdentifier == Self.expectedBundleID
            ? (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String)
            : nil) ?? "0.5.5"
        req.setValue("GeminiWebStudio/\(studioVersion)", forHTTPHeaderField: "User-Agent")
        let (data, resp) = try await URLSession.shared.data(for: req)
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        return (data, code)
    }

    public static func defaultRunner(
        executable: String,
        arguments: [String],
        workingDirectory: String?,
        timeoutSeconds: TimeInterval
    ) async -> ProcessResult {
        let env = BoundedProcessRunner.defaultAugmentedEnvironment(
            extra: ["GIT_TERMINAL_PROMPT": "0"]
        )
        let exec = await BoundedProcessRunner.run(
            executable: executable,
            arguments: arguments,
            workingDirectory: workingDirectory,
            environment: env,
            timeoutSeconds: max(1.0, timeoutSeconds),
            killGraceSeconds: 2.0,
            launchFailureExitCode: 127,
            timeoutExitCode: 124
        )
        return ProcessResult(exitCode: exec.exitCode, stdout: exec.stdout, stderr: exec.stderr)
    }

    // MARK: - Pure Parsers (Unit-Tested)

    public static func compareSemver(_ lhs: String, _ rhs: String) -> Int {
        UpdatePackageVerifier.compareSemver(lhs, rhs)
    }

    public static func parseGitHubReleaseJSON(_ data: Data) -> ParsedGitHubRelease? {
        UpdatePackageVerifier.parseGitHubReleaseJSON(data)
    }

    public static func parseSHA256Sums(_ text: String, filename: String) -> String? {
        UpdatePackageVerifier.parseSHA256Sums(text, filename: filename)
    }

    public static func sha256Hex(of data: Data) -> String {
        UpdatePackageVerifier.sha256Hex(of: data)
    }

    public static func parseCodeSigning(dvOutput: String, drOutput: String) -> CodeSigningStatus {
        UpdatePackageVerifier.parseCodeSigning(dvOutput: dvOutput, drOutput: drOutput)
    }

    // MARK: - Paths & Signing Detection

    public static var managedCacheRepoPath: String {
        "\(NSHomeDirectory())/.local/share/gemini-web-studio/src"
    }

    public func resolveRepoPath() -> String? {
        let fm = FileManager.default
        if let explicit = explicitRepoPath, !explicit.isEmpty,
           fm.fileExists(atPath: (explicit as NSString).appendingPathComponent("scripts/bundle_app.sh")) {
            return explicit
        }
        if let plistPath = Bundle.main.object(forInfoDictionaryKey: "StudioSourceRepoPath") as? String,
           !plistPath.isEmpty,
           fm.fileExists(atPath: (plistPath as NSString).appendingPathComponent("scripts/bundle_app.sh")) {
            return plistPath
        }
        let home = NSHomeDirectory()
        let candidates = [
            "\(home)/Documents/DevProjects/gemini-web-app",
            "\(home)/DevProjects/gemini-web-app",
            "\(home)/gemini-web-app",
        ]
        for candidate in candidates {
            if fm.fileExists(atPath: (candidate as NSString).appendingPathComponent("scripts/bundle_app.sh")) {
                return candidate
            }
        }
        return nil
    }

    func embeddedBuildCommit() -> String? {
        guard let raw = Bundle.main.object(forInfoDictionaryKey: "StudioBuildCommit") as? String else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    func remoteRepoURL() -> String {
        if let raw = Bundle.main.object(forInfoDictionaryKey: "StudioRemoteURL") as? String {
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty { return trimmed }
        }
        return "https://github.com/\(Self.githubRepoSlug).git"
    }

    public func inspectSigning() async -> CodeSigningStatus {
        guard appBundlePath.hasSuffix(".app") else {
            return CodeSigningStatus(isStableSigned: false, authority: "Debug binary (not .app bundle)")
        }
        let dv = await runner("/usr/bin/codesign", ["-dv", "--verbose=2", appBundlePath], nil, 8)
        let dr = await runner("/usr/bin/codesign", ["-dr", "-", appBundlePath], nil, 8)
        return Self.parseCodeSigning(dvOutput: dv.stderr + "\n" + dv.stdout, drOutput: dr.stdout + "\n" + dr.stderr)
    }

    func detectPreferredLocalSigningIdentity() async -> String? {
        let res = await runner("/usr/bin/security", ["find-identity", "-v", "-p", "codesigning"], nil, 8)
        guard res.exitCode == 0 else { return nil }
        let out = res.stdout
        if out.contains("\"Gemini Web Studio Local Signing\"") {
            return "Gemini Web Studio Local Signing"
        }
        for prefix in ["Developer ID Application:", "Apple Development:"] {
            for line in out.split(whereSeparator: \.isNewline) {
                let s = String(line)
                if let range = s.range(of: "\"\(prefix)") {
                    let rest = s[range.lowerBound...]
                    let trimmed = rest.dropFirst()
                    if let endQuote = trimmed.firstIndex(of: "\"") {
                        return String(trimmed[..<endQuote])
                    }
                }
            }
        }
        return nil
    }

    // MARK: - Hot Update (Binary Release .zip first, Source Build fallback)

    public func applyUpdate(
        preferReleaseBinary: Bool = true,
        cachedStatus: AppUpdateStatus? = nil,
        onProgress: ProgressHandler? = nil
    ) async -> UpdateApplyResult {
        if preferReleaseBinary {
            onProgress?("Checking latest GitHub Release…", 0.08)
            let status: AppUpdateStatus
            if let cachedStatus, cachedStatus.releaseAssetURL != nil {
                status = cachedStatus
            } else {
                status = await checkForUpdates()
            }
            if let assetURLStr = status.releaseAssetURL, let assetURL = URL(string: assetURLStr) {
                return await installReleaseBinary(
                    assetURL: assetURL,
                    assetName: status.releaseAssetName ?? "GeminiWebStudio.zip",
                    checksumURL: status.releaseChecksumURL.flatMap(URL.init(string:)),
                    versionLabel: status.latestTag ?? status.latestVersion ?? "latest",
                    onProgress: onProgress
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
