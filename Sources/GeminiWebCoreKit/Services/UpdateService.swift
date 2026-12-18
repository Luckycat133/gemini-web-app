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

public struct AppUpdateStatus: Sendable, Equatable {
    public let currentVersion: String
    public let currentCommit: String?
    public let latestCommit: String?
    public let latestSummary: String?
    public let latestTag: String?
    public let commitsBehind: Int
    public let updateAvailable: Bool
    public let repoPath: String?
    public let repoDirty: Bool
    public let signing: CodeSigningStatus
    public let checkedAt: Date
    public let errorMessage: String?

    public init(
        currentVersion: String,
        currentCommit: String? = nil,
        latestCommit: String? = nil,
        latestSummary: String? = nil,
        latestTag: String? = nil,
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
        self.latestCommit = latestCommit
        self.latestSummary = latestSummary
        self.latestTag = latestTag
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

    private let appBundlePath: String
    private let explicitRepoPath: String?
    private let runner: CommandRunner

    public init(
        appBundlePath: String = Bundle.main.bundlePath,
        repoPath: String? = nil,
        runner: CommandRunner? = nil
    ) {
        self.appBundlePath = appBundlePath
        self.explicitRepoPath = repoPath
        self.runner = runner ?? Self.defaultRunner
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

    public static func parseCodeSigning(dvOutput: String, drOutput: String) -> CodeSigningStatus {
        let combined = dvOutput
        let lines = combined.split(whereSeparator: \.isNewline).map { String($0).trimmingCharacters(in: .whitespaces) }
        var authorities: [String] = []
        var isAdhoc = false
        for line in lines {
            if line.hasPrefix("Authority=") {
                authorities.append(String(line.dropFirst("Authority=".count)))
            } else if line.lowercased() == "signature=adhoc" {
                isAdhoc = true
            }
        }
        let dr = drOutput
            .split(whereSeparator: \.isNewline)
            .map { String($0).trimmingCharacters(in: .whitespaces) }
            .first(where: { $0.contains("designated =>") })
        let drUsesCDHash = dr?.contains("cdhash ") ?? false
        if !authorities.isEmpty && !isAdhoc && !drUsesCDHash {
            return CodeSigningStatus(
                isStableSigned: true,
                authority: authorities.first ?? "Signed Certificate",
                designatedRequirement: dr
            )
        }
        if isAdhoc || drUsesCDHash {
            return CodeSigningStatus(
                isStableSigned: false,
                authority: "Ad-hoc (resets macOS TCC on update)",
                designatedRequirement: dr
            )
        }
        return CodeSigningStatus(
            isStableSigned: false,
            authority: "Unsigned / Unknown",
            designatedRequirement: dr
        )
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

    public func inspectSigning() async -> CodeSigningStatus {
        guard appBundlePath.hasSuffix(".app") else {
            return CodeSigningStatus(isStableSigned: false, authority: "Debug binary (not .app bundle)")
        }
        let dv = await runner("/usr/bin/codesign", ["-dv", "--verbose=2", appBundlePath], nil, 8)
        let dr = await runner("/usr/bin/codesign", ["-dr", "-", appBundlePath], nil, 8)
        // codesign prints metadata to stderr
        return Self.parseCodeSigning(dvOutput: dv.stderr + "\n" + dv.stdout, drOutput: dr.stdout + "\n" + dr.stderr)
    }

    public static var managedCacheRepoPath: String {
        "\(NSHomeDirectory())/.local/share/gemini-web-studio/src"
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
        return "https://github.com/Luckycat133/gemini-web-app.git"
    }

    private func checkViaGitHubAPI(
        version: String,
        currentCommit: String?,
        repoPath: String?,
        signing: CodeSigningStatus
    ) async -> AppUpdateStatus? {
        guard let url = URL(string: "https://api.github.com/repos/Luckycat133/gemini-web-app/commits/main") else {
            return nil
        }
        var req = URLRequest(url: url, timeoutInterval: 10)
        req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        req.setValue("GeminiWebStudio/\(version)", forHTTPHeaderField: "User-Agent")
        guard let (data, resp) = try? await URLSession.shared.data(for: req),
              let http = resp as? HTTPURLResponse,
              (200..<300).contains(http.statusCode),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let sha = json["sha"] as? String else {
            return nil
        }
        let shortLatest = String(sha.prefix(7))
        let commitObj = json["commit"] as? [String: Any]
        let rawMsg = (commitObj?["message"] as? String) ?? ""
        let summary = rawMsg.split(whereSeparator: \.isNewline).first.map(String.init)
        let isBehind: Bool = {
            guard let cur = currentCommit, !cur.isEmpty else { return false }
            return !sha.hasPrefix(cur) && cur != shortLatest
        }()
        return AppUpdateStatus(
            currentVersion: version,
            currentCommit: currentCommit,
            latestCommit: shortLatest,
            latestSummary: summary,
            latestTag: nil,
            commitsBehind: isBehind ? 1 : 0,
            updateAvailable: isBehind,
            repoPath: repoPath ?? Self.managedCacheRepoPath,
            repoDirty: false,
            signing: signing,
            checkedAt: Date(),
            errorMessage: nil
        )
    }

    public func checkForUpdates() async -> AppUpdateStatus {
        let version = (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String) ?? "0.1.0"
        let signing = await inspectSigning()
        let buildCommit = embeddedBuildCommit()
        let repo = resolveRepoPath()

        if let repo {
            let headRes = await runner("/usr/bin/git", ["rev-parse", "--short", "HEAD"], repo, 8)
            let localReadable = headRes.exitCode == 0
            let currentCommit = localReadable
                ? headRes.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
                : buildCommit

            if localReadable {
                let statusRes = await runner("/usr/bin/git", ["status", "--porcelain"], repo, 8)
                let isDirty = statusRes.exitCode == 0 && !statusRes.stdout.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty

                let fetchRes = await runner("/usr/bin/git", ["fetch", "--quiet", "origin", "main"], repo, 20)
                if fetchRes.exitCode == 0 {
                    let countRes = await runner("/usr/bin/git", ["rev-list", "--count", "HEAD..origin/main"], repo, 8)
                    let behind = Int(countRes.stdout.trimmingCharacters(in: .whitespacesAndNewlines)) ?? 0

                    let latestRes = await runner("/usr/bin/git", ["log", "-1", "--format=%h%n%s", "origin/main"], repo, 8)
                    let latestLines = latestRes.stdout.split(whereSeparator: \.isNewline).map(String.init)
                    let latestCommit = latestLines.first
                    let latestSummary = latestLines.count > 1 ? latestLines[1] : nil

                    let tagRes = await runner("/usr/bin/git", ["describe", "--tags", "--abbrev=0", "origin/main"], repo, 8)
                    let latestTag = tagRes.exitCode == 0 ? tagRes.stdout.trimmingCharacters(in: .whitespacesAndNewlines) : nil

                    return AppUpdateStatus(
                        currentVersion: version,
                        currentCommit: currentCommit,
                        latestCommit: latestCommit,
                        latestSummary: latestSummary,
                        latestTag: latestTag,
                        commitsBehind: behind,
                        updateAvailable: behind > 0,
                        repoPath: repo,
                        repoDirty: isDirty,
                        signing: signing,
                        checkedAt: Date(),
                        errorMessage: nil
                    )
                }

                // Local git fetch failed (e.g., offline or credential issue) — try public GitHub API before surfacing error.
                if let apiStatus = await checkViaGitHubAPI(
                    version: version,
                    currentCommit: currentCommit,
                    repoPath: repo,
                    signing: signing
                ) {
                    return apiStatus
                }
                let err = fetchRes.stderr.trimmingCharacters(in: .whitespacesAndNewlines)
                return AppUpdateStatus(
                    currentVersion: version,
                    currentCommit: currentCommit,
                    repoPath: repo,
                    repoDirty: isDirty,
                    signing: signing,
                    checkedAt: Date(),
                    errorMessage: err.isEmpty ? "git fetch failed (exit \(fetchRes.exitCode))" : err
                )
            }
        }

        // Fallback when local source repo is absent or protected by macOS Documents TCC: check GitHub API directly.
        if let apiStatus = await checkViaGitHubAPI(
            version: version,
            currentCommit: buildCommit,
            repoPath: Self.managedCacheRepoPath,
            signing: signing
        ) {
            return apiStatus
        }

        return AppUpdateStatus(
            currentVersion: version,
            currentCommit: buildCommit,
            repoPath: repo,
            signing: signing,
            checkedAt: Date(),
            errorMessage: "Unable to check origin/main (offline or Documents folder access not granted)."
        )
    }

    public func applyUpdate() async -> UpdateApplyResult {
        var targetRepo: String?
        if let local = resolveRepoPath() {
            let probe = await runner("/usr/bin/git", ["status", "--porcelain"], local, 8)
            if probe.exitCode == 0 {
                let branchRes = await runner("/usr/bin/git", ["rev-parse", "--abbrev-ref", "HEAD"], local, 8)
                let branch = branchRes.exitCode == 0
                    ? branchRes.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
                    : ""
                if !branch.isEmpty && branch != "main" {
                    // Do not pull into a non-main developer branch; use the isolated managed mirror instead.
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
            // Use ~/.local/share/gemini-web-studio/src (outside ~/Documents so macOS never blocks TCC).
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
            message: "Updated and installed ~/Applications/Gemini Web Studio.app. Relaunching…",
            shouldRelaunch: true
        )
    }

    public static func scheduleRelaunchAndTerminate(appPath: String = "\(NSHomeDirectory())/Applications/Gemini Web Studio.app") {
        let helper = Process()
        helper.executableURL = URL(fileURLWithPath: "/bin/sh")
        helper.arguments = ["-c", "sleep 0.7; open \"$1\"", "_", appPath]
        try? helper.run()
    }
}
