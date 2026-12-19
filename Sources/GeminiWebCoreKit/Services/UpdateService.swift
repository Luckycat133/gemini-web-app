import CryptoKit
import Foundation

public struct CodeSigningStatus: Sendable, Equatable {
    public let isStableSigned: Bool
    public let authority: String
    public let designatedRequirement: String?

    public init(isStableSigned: Bool, authority: String, designatedRequirement: String? = nil) {
        self.isStableSigned = isStableSigned
        self.authority = authority
        self.designatedRequirement = designatedRequirement
    }
}

public struct ParsedGitHubRelease: Sendable, Equatable {
    public let tagName: String
    public let version: String
    public let title: String
    public let notes: String
    public let htmlURL: String?
    public let zipAssetName: String?
    public let zipAssetURL: String?
    public let zipAssetSize: Int64?
    public let checksumURL: String?

    public init(
        tagName: String,
        version: String,
        title: String,
        notes: String,
        htmlURL: String?,
        zipAssetName: String?,
        zipAssetURL: String?,
        zipAssetSize: Int64?,
        checksumURL: String?
    ) {
        self.tagName = tagName
        self.version = version
        self.title = title
        self.notes = notes
        self.htmlURL = htmlURL
        self.zipAssetName = zipAssetName
        self.zipAssetURL = zipAssetURL
        self.zipAssetSize = zipAssetSize
        self.checksumURL = checksumURL
    }
}

public struct AppUpdateStatus: Sendable, Equatable {
    public let currentVersion: String
    public let currentCommit: String?
    public let latestVersion: String?
    public let latestCommit: String?
    public let latestSummary: String?
    public let latestTag: String?
    public let releaseNotes: String?
    public let releaseAssetName: String?
    public let releaseAssetURL: String?
    public let releaseAssetSize: Int64?
    public let releaseChecksumURL: String?
    public let releasePageURL: String?
    public let commitsBehind: Int
    public let updateAvailable: Bool
    public let repoPath: String?
    public let repoDirty: Bool
    public let signing: CodeSigningStatus
    public let checkedAt: Date
    public let errorMessage: String?

    public var canHotUpdateBinary: Bool {
        releaseAssetURL != nil
    }

    public init(
        currentVersion: String,
        currentCommit: String? = nil,
        latestVersion: String? = nil,
        latestCommit: String? = nil,
        latestSummary: String? = nil,
        latestTag: String? = nil,
        releaseNotes: String? = nil,
        releaseAssetName: String? = nil,
        releaseAssetURL: String? = nil,
        releaseAssetSize: Int64? = nil,
        releaseChecksumURL: String? = nil,
        releasePageURL: String? = nil,
        commitsBehind: Int = 0,
        updateAvailable: Bool = false,
        repoPath: String? = nil,
        repoDirty: Bool = false,
        signing: CodeSigningStatus = CodeSigningStatus(isStableSigned: false, authority: "Unknown"),
        checkedAt: Date = Date(),
        errorMessage: String? = nil
    ) {
        self.currentVersion = currentVersion
        self.currentCommit = currentCommit
        self.latestVersion = latestVersion
        self.latestCommit = latestCommit
        self.latestSummary = latestSummary
        self.latestTag = latestTag
        self.releaseNotes = releaseNotes
        self.releaseAssetName = releaseAssetName
        self.releaseAssetURL = releaseAssetURL
        self.releaseAssetSize = releaseAssetSize
        self.releaseChecksumURL = releaseChecksumURL
        self.releasePageURL = releasePageURL
        self.commitsBehind = commitsBehind
        self.updateAvailable = updateAvailable
        self.repoPath = repoPath
        self.repoDirty = repoDirty
        self.signing = signing
        self.checkedAt = checkedAt
        self.errorMessage = errorMessage
    }
}

public struct UpdateApplyResult: Sendable, Equatable {
    public let ok: Bool
    public let message: String
    public let shouldRelaunch: Bool

    public init(ok: Bool, message: String, shouldRelaunch: Bool = false) {
        self.ok = ok
        self.message = message
        self.shouldRelaunch = shouldRelaunch
    }
}

public struct ProcessResult: Sendable, Equatable {
    public let exitCode: Int32
    public let stdout: String
    public let stderr: String

    public init(exitCode: Int32, stdout: String, stderr: String) {
        self.exitCode = exitCode
        self.stdout = stdout
        self.stderr = stderr
    }
}

public final class UpdateService: @unchecked Sendable {
    public typealias CommandRunner = @Sendable (String, [String], String?, TimeInterval) async -> ProcessResult
    public typealias DataFetcher = @Sendable (URL, TimeInterval) async throws -> (Data, Int)
    public typealias ProgressHandler = @Sendable (String, Double?) -> Void

    public static let githubRepoSlug = "Luckycat133/gemini-web-app"
    public static let expectedBundleID = "com.gemini-web-mcp.studio"

    private let appBundlePath: String
    private let explicitRepoPath: String?
    private let explicitCurrentVersion: String?
    private let runner: CommandRunner
    private let fetcher: DataFetcher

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
            : nil) ?? "0.4.2"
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
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let proc = Process()
                proc.executableURL = URL(fileURLWithPath: executable)
                proc.arguments = arguments
                var env = ProcessInfo.processInfo.environment
                let home = NSHomeDirectory()
                let basePath = env["PATH"] ?? "/usr/bin:/bin:/usr/sbin:/sbin"
                env["PATH"] = "\(home)/.local/bin:/opt/homebrew/bin:/usr/local/bin:\(basePath)"
                env["GIT_TERMINAL_PROMPT"] = "0"
                proc.environment = env
                if let wd = workingDirectory, !wd.isEmpty {
                    proc.currentDirectoryURL = URL(fileURLWithPath: wd)
                }
                let outPipe = Pipe()
                let errPipe = Pipe()
                proc.standardOutput = outPipe
                proc.standardError = errPipe

                final class Buffer: @unchecked Sendable {
                    let lock = NSLock()
                    var out = Data()
                    var err = Data()
                    var timedOut = false
                }
                let buf = Buffer()

                outPipe.fileHandleForReading.readabilityHandler = { handle in
                    let chunk = handle.availableData
                    if chunk.isEmpty {
                        handle.readabilityHandler = nil
                    } else {
                        buf.lock.lock()
                        buf.out.append(chunk)
                        buf.lock.unlock()
                    }
                }
                errPipe.fileHandleForReading.readabilityHandler = { handle in
                    let chunk = handle.availableData
                    if chunk.isEmpty {
                        handle.readabilityHandler = nil
                    } else {
                        buf.lock.lock()
                        buf.err.append(chunk)
                        buf.lock.unlock()
                    }
                }

                let timer = DispatchSource.makeTimerSource(queue: .global(qos: .utility))
                timer.schedule(deadline: .now() + max(1.0, timeoutSeconds))
                timer.setEventHandler {
                    buf.lock.lock()
                    buf.timedOut = true
                    buf.lock.unlock()
                    if proc.isRunning {
                        proc.terminate()
                        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 2.0) {
                            if proc.isRunning {
                                kill(proc.processIdentifier, SIGKILL)
                            }
                        }
                    }
                }

                do {
                    try proc.run()
                    timer.resume()
                    proc.waitUntilExit()
                    timer.cancel()
                } catch {
                    timer.cancel()
                    outPipe.fileHandleForReading.readabilityHandler = nil
                    errPipe.fileHandleForReading.readabilityHandler = nil
                    continuation.resume(returning: ProcessResult(exitCode: 127, stdout: "", stderr: error.localizedDescription))
                    return
                }

                outPipe.fileHandleForReading.readabilityHandler = nil
                errPipe.fileHandleForReading.readabilityHandler = nil
                let tailOut = (try? outPipe.fileHandleForReading.readToEnd()) ?? Data()
                let tailErr = (try? errPipe.fileHandleForReading.readToEnd()) ?? Data()
                buf.lock.lock()
                buf.out.append(tailOut)
                buf.err.append(tailErr)
                let stdout = String(data: buf.out, encoding: .utf8) ?? ""
                let stderr = String(data: buf.err, encoding: .utf8) ?? ""
                let timedOut = buf.timedOut
                buf.lock.unlock()

                let code: Int32 = timedOut ? 124 : proc.terminationStatus
                continuation.resume(returning: ProcessResult(exitCode: code, stdout: stdout, stderr: stderr))
            }
        }
    }

    // MARK: - Pure Parsers (Unit-Tested)

    public static func compareSemver(_ lhs: String, _ rhs: String) -> Int {
        func parts(_ raw: String) -> [Int] {
            var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            if s.hasPrefix("v") || s.hasPrefix("V") {
                s.removeFirst()
            }
            if let dash = s.firstIndex(of: "-") {
                s = String(s[..<dash])
            }
            return s.split(separator: ".").map { Int($0) ?? 0 }
        }
        let a = parts(lhs)
        let b = parts(rhs)
        let n = max(a.count, b.count)
        for i in 0..<n {
            let av = i < a.count ? a[i] : 0
            let bv = i < b.count ? b[i] : 0
            if av != bv {
                return av < bv ? -1 : 1
            }
        }
        return 0
    }

    public static func parseGitHubReleaseJSON(_ data: Data) -> ParsedGitHubRelease? {
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let tag = obj["tag_name"] as? String, !tag.isEmpty else {
            return nil
        }
        let version = (tag.hasPrefix("v") || tag.hasPrefix("V")) ? String(tag.dropFirst()) : tag
        let title = (obj["name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let notes = (obj["body"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let htmlURL = obj["html_url"] as? String
        let assets = (obj["assets"] as? [[String: Any]]) ?? []

        var zipName: String?
        var zipURL: String?
        var zipSize: Int64?
        var checksumURL: String?

        // Prefer arm64/universal zip matching macOS Apple Silicon, else any .zip asset.
        let zipAssets = assets.filter {
            let name = ($0["name"] as? String ?? "").lowercased()
            return name.hasSuffix(".zip")
        }
        let preferredZip = zipAssets.first(where: {
            let n = ($0["name"] as? String ?? "").lowercased()
            return n.contains("universal") || n.contains("arm64") || n.contains("macos")
        }) ?? zipAssets.first

        if let preferredZip {
            zipName = preferredZip["name"] as? String
            zipURL = preferredZip["browser_download_url"] as? String
            if let sz = preferredZip["size"] as? NSNumber {
                zipSize = sz.int64Value
            }
        }
        if let shaAsset = assets.first(where: {
            let n = ($0["name"] as? String ?? "").lowercased()
            return n.contains("sha256") || n.hasSuffix(".sha256")
        }) {
            checksumURL = shaAsset["browser_download_url"] as? String
        }

        return ParsedGitHubRelease(
            tagName: tag,
            version: version,
            title: (title?.isEmpty == false ? title! : tag),
            notes: notes,
            htmlURL: htmlURL,
            zipAssetName: zipName,
            zipAssetURL: zipURL,
            zipAssetSize: zipSize,
            checksumURL: checksumURL
        )
    }

    public static func parseSHA256Sums(_ text: String, filename: String) -> String? {
        for rawLine in text.split(whereSeparator: \.isNewline) {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            if line.isEmpty { continue }
            let parts = line.split(maxSplits: 1, omittingEmptySubsequences: true, whereSeparator: { $0 == " " || $0 == "\t" })
            guard parts.count == 2 else { continue }
            let digest = String(parts[0]).lowercased()
            var name = String(parts[1]).trimmingCharacters(in: .whitespaces)
            if name.hasPrefix("*") { name.removeFirst() }
            if name == filename || (name as NSString).lastPathComponent == filename {
                if digest.count == 64 {
                    return digest
                }
            }
        }
        return nil
    }

    public static func sha256Hex(of data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    public static func parseCodeSigning(dvOutput: String, drOutput: String) -> CodeSigningStatus {
        let lines = dvOutput.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }
        let authorities = lines.compactMap { line -> String? in
            guard line.hasPrefix("Authority=") else { return nil }
            return String(line.dropFirst("Authority=".count))
        }
        let isAdhoc = lines.contains { $0 == "Signature=adhoc" } || authorities.isEmpty
        let drLine = drOutput
            .split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .first { $0.contains("designated =>") }
        let usesCDHashOnly = (drLine?.contains("cdhash") ?? false) && !(drLine?.contains("certificate") ?? false)
        let stable = !isAdhoc && !usesCDHashOnly
        let authorityLabel = authorities.first ?? (isAdhoc ? "Ad-hoc (resets TCC permissions on rebuild)" : "Unsigned")
        return CodeSigningStatus(
            isStableSigned: stable,
            authority: authorityLabel,
            designatedRequirement: drLine
        )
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

    private func embeddedBuildCommit() -> String? {
        guard let raw = Bundle.main.object(forInfoDictionaryKey: "StudioBuildCommit") as? String else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    private func remoteRepoURL() -> String {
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

    private func detectPreferredLocalSigningIdentity() async -> String? {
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

    // MARK: - Check for Updates (GitHub Releases first, then origin/main fallback)

    private func fetchLatestGitHubRelease() async -> ParsedGitHubRelease? {
        guard let url = URL(string: "https://api.github.com/repos/\(Self.githubRepoSlug)/releases/latest") else {
            return nil
        }
        guard let (data, code) = try? await fetcher(url, 12), (200..<300).contains(code) else {
            return nil
        }
        return Self.parseGitHubReleaseJSON(data)
    }

    private func fetchLatestMainCommit() async -> (sha: String, summary: String?)? {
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
            return "0.4.2"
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
            try fm.createDirectory(at: tmpRoot, withIntermediateDirectories: true)
            onProgress?("Downloading \(assetName)…", 0.20)
            let (zipData, code) = try await fetcher(assetURL, 120)
            guard (200..<300).contains(code), !zipData.isEmpty else {
                return UpdateApplyResult(ok: false, message: "Download failed for \(assetName) (HTTP \(code)).")
            }

            if let checksumURL {
                onProgress?("Verifying SHA-256 digest…", 0.48)
                let (sumData, sumCode) = try await fetcher(checksumURL, 20)
                if (200..<300).contains(sumCode),
                   let sumText = String(data: sumData, encoding: .utf8),
                   let expected = Self.parseSHA256Sums(sumText, filename: assetName) {
                    let actual = Self.sha256Hex(of: zipData)
                    guard actual == expected else {
                        return UpdateApplyResult(
                            ok: false,
                            message: "SHA-256 verification failed for \(assetName). Aborting update for safety."
                        )
                    }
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

            guard let extractedApp = findAppBundle(in: extractDir) else {
                return UpdateApplyResult(ok: false, message: "Downloaded archive did not contain Gemini Web Studio.app.")
            }

            // Validate bundle identifier before replacing installed app
            let plistURL = extractedApp.appendingPathComponent("Contents/Info.plist")
            guard let plistData = try? Data(contentsOf: plistURL),
                  let plist = try? PropertyListSerialization.propertyList(from: plistData, format: nil) as? [String: Any],
                  let bid = plist["CFBundleIdentifier"] as? String,
                  bid == Self.expectedBundleID else {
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

            try? fm.removeItem(atPath: destPath)
            try fm.moveItem(atPath: stagingPath, toPath: destPath)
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

    private func findAppBundle(in directory: URL) -> URL? {
        let fm = FileManager.default
        let direct = directory.appendingPathComponent("Gemini Web Studio.app")
        if fm.fileExists(atPath: direct.path) { return direct }
        guard let items = try? fm.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil) else { return nil }
        for item in items {
            if item.pathExtension == "app" { return item }
            let nested = item.appendingPathComponent("Gemini Web Studio.app")
            if fm.fileExists(atPath: nested.path) { return nested }
        }
        return nil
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
