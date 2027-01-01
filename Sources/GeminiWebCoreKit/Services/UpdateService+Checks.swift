import Foundation

extension UpdateService {
    // MARK: - Check for Updates (GitHub Releases first, then origin/main fallback)

    func fetchLatestGitHubRelease() async -> ParsedGitHubRelease? {
        guard let url = URL(string: "https://api.github.com/repos/\(Self.githubRepoSlug)/releases/latest") else {
            return nil
        }
        guard let (data, code) = try? await fetcher(url, 12), (200..<300).contains(code) else {
            return nil
        }
        return Self.parseGitHubReleaseJSON(data)
    }

    func fetchLatestMainCommit() async -> (sha: String, summary: String?)? {
        guard let url = URL(string: "https://api.github.com/repos/\(Self.githubRepoSlug)/commits/main") else {
            return nil
        }
        guard let (data, code) = try? await fetcher(url, 10),
              (200..<300).contains(code),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let sha = json["sha"] as? String else {
            return nil
        }
        let commitObj = json["commit"] as? [String: Any]
        let rawMsg = (commitObj?["message"] as? String) ?? ""
        let summary = rawMsg.split(whereSeparator: \.isNewline).first.map(String.init)
        return (String(sha.prefix(7)), summary)
    }

    public func checkForUpdates() async -> AppUpdateStatus {
        let version: String = {
            if let explicit = explicitCurrentVersion, !explicit.isEmpty { return explicit }
            if Bundle.main.bundleIdentifier == Self.expectedBundleID,
               let bundleVer = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String,
               !bundleVer.isEmpty {
                return bundleVer
            }
            return "0.5.5"
        }()
        let signing = await inspectSigning()
        let buildCommit = embeddedBuildCommit()
        let repo = resolveRepoPath()

        var currentCommit = buildCommit
        var isDirty = false
        var localBehind = 0
        var localLatestCommit: String?
        var localLatestSummary: String?
        var localTag: String?

        if let repo {
            let headRes = await runner("/usr/bin/git", ["rev-parse", "--short", "HEAD"], repo, 8)
            if headRes.exitCode == 0 {
                let parsed = headRes.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
                if !parsed.isEmpty { currentCommit = parsed }
                let statusRes = await runner("/usr/bin/git", ["status", "--porcelain"], repo, 8)
                isDirty = statusRes.exitCode == 0 && !statusRes.stdout.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty

                let fetchRes = await runner("/usr/bin/git", ["fetch", "--quiet", "origin", "main"], repo, 18)
                if fetchRes.exitCode == 0 {
                    let countRes = await runner("/usr/bin/git", ["rev-list", "--count", "HEAD..origin/main"], repo, 8)
                    localBehind = Int(countRes.stdout.trimmingCharacters(in: .whitespacesAndNewlines)) ?? 0
                    let latestRes = await runner("/usr/bin/git", ["log", "-1", "--format=%h%n%s", "origin/main"], repo, 8)
                    let lines = latestRes.stdout.split(whereSeparator: \.isNewline).map(String.init)
                    localLatestCommit = lines.first
                    localLatestSummary = lines.count > 1 ? lines[1] : nil
                    let tagRes = await runner("/usr/bin/git", ["describe", "--tags", "--abbrev=0", "origin/main"], repo, 8)
                    if tagRes.exitCode == 0 {
                        localTag = tagRes.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
                    }
                }
            }
        }

        // 1. Primary consumer channel: GitHub Releases prebuilt binary (.zip)
        if let release = await fetchLatestGitHubRelease() {
            let releaseIsNewer = Self.compareSemver(release.version, version) > 0
            return AppUpdateStatus(
                currentVersion: version,
                currentCommit: currentCommit,
                latestVersion: release.version,
                latestCommit: localLatestCommit,
                latestSummary: release.title,
                latestTag: release.tagName,
                releaseNotes: release.notes.isEmpty ? nil : release.notes,
                releaseAssetName: release.zipAssetName,
                releaseAssetURL: release.zipAssetURL,
                releaseAssetSize: release.zipAssetSize,
                releaseChecksumURL: release.checksumURL,
                releasePageURL: release.htmlURL,
                commitsBehind: localBehind,
                updateAvailable: releaseIsNewer,
                repoPath: repo ?? Self.managedCacheRepoPath,
                repoDirty: isDirty,
                signing: signing,
                checkedAt: Date(),
                errorMessage: nil
            )
        }

        // 2. Fallback when no GitHub Release exists yet: origin/main commit check
        if let localLatestCommit {
            return AppUpdateStatus(
                currentVersion: version,
                currentCommit: currentCommit,
                latestVersion: version,
                latestCommit: localLatestCommit,
                latestSummary: localLatestSummary,
                latestTag: localTag,
                commitsBehind: localBehind,
                updateAvailable: localBehind > 0,
                repoPath: repo,
                repoDirty: isDirty,
                signing: signing,
                checkedAt: Date(),
                errorMessage: nil
            )
        }

        if let remoteMain = await fetchLatestMainCommit() {
            let isBehind = currentCommit.map { !$0.isEmpty && !remoteMain.sha.hasPrefix($0) && $0 != remoteMain.sha } ?? false
            return AppUpdateStatus(
                currentVersion: version,
                currentCommit: currentCommit,
                latestVersion: version,
                latestCommit: remoteMain.sha,
                latestSummary: remoteMain.summary,
                commitsBehind: isBehind ? 1 : 0,
                updateAvailable: isBehind,
                repoPath: repo ?? Self.managedCacheRepoPath,
                repoDirty: isDirty,
                signing: signing,
                checkedAt: Date(),
                errorMessage: nil
            )
        }

        return AppUpdateStatus(
            currentVersion: version,
            currentCommit: currentCommit,
            repoPath: repo,
            repoDirty: isDirty,
            signing: signing,
            checkedAt: Date(),
            errorMessage: "Unable to reach GitHub Releases or origin/main (offline?)."
        )
    }
}
