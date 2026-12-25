import Foundation
import Darwin

public struct CookieRefreshService: Sendable {
    private static func isoTimestamp(_ date: Date = Date()) -> String {
        date.ISO8601Format()
    }

    public let cliURL: URL
    public let statusFileURL: URL
    public let cookieCacheURL: URL
    private let freshnessSeconds: TimeInterval
    private let timeoutSeconds: TimeInterval
    private let killGraceSeconds: TimeInterval
    private let environmentOverride: [String: String]?
    private let chromeWakeHandler: (@Sendable () -> Bool)?

    public init(
        cliURL: URL? = nil,
        statusFileURL: URL? = nil,
        cookieCacheURL: URL? = nil,
        freshnessSeconds: TimeInterval = 50 * 60,
        timeoutSeconds: TimeInterval = 90,
        killGraceSeconds: TimeInterval = 3,
        environment: [String: String]? = nil,
        chromeWakeHandler: (@Sendable () -> Bool)? = nil
    ) {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let env = environment ?? ProcessInfo.processInfo.environment
        self.cliURL = cliURL ?? home.appendingPathComponent(".local/bin/gemini-web-cli")
        self.statusFileURL = statusFileURL
            ?? home.appendingPathComponent(".local/state/gemini-web-mcp/cookie-refresh/status.json")
        self.cookieCacheURL = Self.resolveCookieCacheURL(
            explicitURL: cookieCacheURL,
            environment: env,
            homeDirectory: home
        )
        self.freshnessSeconds = freshnessSeconds
        self.timeoutSeconds = max(0.1, timeoutSeconds)
        self.killGraceSeconds = max(0.1, killGraceSeconds)
        self.environmentOverride = environment
        if let chromeWakeHandler {
            self.chromeWakeHandler = chromeWakeHandler
        } else if ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil {
            self.chromeWakeHandler = nil
        } else {
            self.chromeWakeHandler = Self.defaultWakeChromeForStaleCookies
        }
    }

    public static func resolveCookieCacheURL(
        explicitURL: URL? = nil,
        environment: [String: String] = ProcessInfo.processInfo.environment,
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser
    ) -> URL {
        if let explicitURL {
            return explicitURL
        }
        if let raw = environment["GEMINI_COOKIE_PATH"]?.trimmingCharacters(in: .whitespacesAndNewlines),
           !raw.isEmpty {
            return Self.normalizeCachePath(raw)
        }
        return homeDirectory.appendingPathComponent(".local/state/gemini-web-mcp/cookies/.cli_browser_session.json")
    }

    private static func normalizeCachePath(_ raw: String) -> URL {
        let expanded = (raw as NSString).expandingTildeInPath
        let url = URL(fileURLWithPath: expanded)
        var isDir: ObjCBool = false
        if FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir) {
            return isDir.boolValue ? url.appendingPathComponent(".cli_browser_session.json") : url
        }
        if url.pathExtension.lowercased() == "json" {
            return url
        }
        return url.appendingPathComponent(".cli_browser_session.json")
    }

    public func readLastStatus() -> CookieRefreshStatus? {
        guard let data = try? SecureFileIO.readRegularFileNoFollow(statusFileURL) else { return nil }
        return try? SecureFileIO.sharedJSONDecoder.decode(CookieRefreshStatus.self, from: data)
    }

    public func cookieCacheInfo() -> (fresh: Bool, modifiedAt: Date?) {
        cookieCacheInfo(at: cookieCacheURL)
    }

    private func cookieCacheInfo(at url: URL) -> (fresh: Bool, modifiedAt: Date?) {
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: url.path),
              let modified = attrs[.modificationDate] as? Date
        else {
            return (false, nil)
        }
        let age = Date().timeIntervalSince(modified)
        return (age >= 0 && age <= freshnessSeconds, modified)
    }

    public func runOnce(mode: String = "once") async -> CookieRefreshStatus {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                continuation.resume(returning: self.runOnceSync(mode: mode))
            }
        }
    }

    public func runOnceSync(mode: String = "once") -> CookieRefreshStatus {
        var status = executeCLIRefresh(mode: mode)
        if !status.ok,
           let err = status.error,
           err.contains("BROWSER_COOKIE_AUTH_REJECTED"),
           let wake = chromeWakeHandler,
           wake() {
            status = executeCLIRefresh(mode: mode)
        }
        writeReceipt(status)
        return status
    }

    private func executeCLIRefresh(mode: String) -> CookieRefreshStatus {
        let nowISO = Self.isoTimestamp()
        let pid = Int(ProcessInfo.processInfo.processIdentifier)

        guard FileManager.default.isExecutableFile(atPath: cliURL.path) else {
            return CookieRefreshStatus(
                checkedAt: nowISO,
                mode: mode,
                ok: false,
                pid: pid,
                verified: false,
                error: "gemini-web-cli not found at \(cliURL.path)"
            )
        }

        let startedAt = Date()
        let preRunMtime = cookieCacheInfo(at: cookieCacheURL).modifiedAt

        var env = environmentOverride ?? ProcessInfo.processInfo.environment
        let homePath = env["HOME"] ?? FileManager.default.homeDirectoryForCurrentUser.path
        let defaultPath = "\(homePath)/.local/bin:/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin"
        env["PATH"] = env["PATH"].map { "\($0):\(defaultPath)" } ?? defaultPath

        let exec = BoundedProcessRunner.runSync(
            executable: cliURL.path,
            arguments: ["refresh-cookies"],
            environment: env,
            timeoutSeconds: self.timeoutSeconds,
            killGraceSeconds: self.killGraceSeconds,
            launchFailureExitCode: -1
        )

        if let launchError = exec.launchError {
            return CookieRefreshStatus(
                checkedAt: nowISO,
                mode: mode,
                ok: false,
                pid: pid,
                verified: false,
                error: launchError
            )
        }

        let timedOut = exec.timedOut
        let outText = exec.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
        let errText = exec.stderr.trimmingCharacters(in: .whitespacesAndNewlines)
        let parsedStdout = Self.parseStructuredStdout(outText)

        let ok = !timedOut && (exec.exitCode == 0)

        let targetCacheURL: URL = {
            if let reportedPath = parsedStdout.cachePath?.trimmingCharacters(in: .whitespacesAndNewlines),
               !reportedPath.isEmpty {
                return Self.normalizeCachePath(reportedPath)
            }
            return cookieCacheURL
        }()

        let cache = cookieCacheInfo(at: targetCacheURL)
        let cacheUpdated: Bool = {
            guard cache.fresh, let postMtime = cache.modifiedAt else { return false }
            if targetCacheURL.standardizedFileURL == cookieCacheURL.standardizedFileURL {
                if let preMtime = preRunMtime {
                    return postMtime > preMtime
                }
                return true
            }
            // Different path reported via stdout data.cache_path; verify it was touched during this run.
            return postMtime >= startedAt.addingTimeInterval(-1.0)
        }()

        let sanitizedErr: String?
        if ok {
            sanitizedErr = nil
        } else if timedOut {
            let formatted = self.timeoutSeconds >= 1.0
                ? "\(Int(self.timeoutSeconds.rounded()))s"
                : String(format: "%.1fs", self.timeoutSeconds)
            sanitizedErr = "Cookie refresh timed out after \(formatted)"
        } else if let structuredErr = parsedStdout.errorMessage, !structuredErr.isEmpty {
            sanitizedErr = Self.sanitizeErrorSnippet(structuredErr)
        } else if !errText.isEmpty {
            sanitizedErr = Self.sanitizeErrorSnippet(errText)
        } else if !outText.isEmpty {
            sanitizedErr = Self.sanitizeErrorSnippet(outText)
        } else {
            sanitizedErr = "exit \(exec.exitCode)"
        }

        return CookieRefreshStatus(
            checkedAt: Self.isoTimestamp(),
            mode: mode,
            ok: ok,
            pid: pid,
            verified: ok && cacheUpdated,
            error: sanitizedErr
        )
    }

    /// When Chrome is closed or hasn't visited gemini.google.com recently, Google's DBSC rotation
    /// rejects the stale __Secure-1PSIDTS on disk. Silently wake Chrome in background (-g) to
    /// refresh Default/Cookies, then quit Chrome if we launched it.
    private static func defaultWakeChromeForStaleCookies() -> Bool {
        let chromeCookies = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/Google/Chrome/Default/Cookies")
        guard let preAttrs = try? FileManager.default.attributesOfItem(atPath: chromeCookies.path),
              let preMtime = preAttrs[.modificationDate] as? Date
        else {
            return false
        }
        // If Chrome already flushed cookies in the last 45s, waking again won't help.
        if Date().timeIntervalSince(preMtime) < 45 {
            return false
        }

        let wasRunning: Bool = {
            let check = Process()
            check.executableURL = URL(fileURLWithPath: "/usr/bin/pgrep")
            check.arguments = ["-x", "Google Chrome"]
            check.standardOutput = FileHandle.nullDevice
            check.standardError = FileHandle.nullDevice
            do {
                try check.run()
                check.waitUntilExit()
                return check.terminationStatus == 0
            } catch {
                return true
            }
        }()

        let opener = Process()
        opener.executableURL = URL(fileURLWithPath: "/usr/bin/open")
        opener.arguments = ["-g", "-a", "Google Chrome", "https://gemini.google.com/app"]
        opener.standardOutput = FileHandle.nullDevice
        opener.standardError = FileHandle.nullDevice
        do {
            try opener.run()
            opener.waitUntilExit()
            guard opener.terminationStatus == 0 else { return false }
        } catch {
            return false
        }

        var flushed = false
        let deadline = Date().addingTimeInterval(wasRunning ? 35 : 14)
        while Date() < deadline {
            Thread.sleep(forTimeInterval: 1.0)
            if let attrs = try? FileManager.default.attributesOfItem(atPath: chromeCookies.path),
               let mtime = attrs[.modificationDate] as? Date,
               mtime > preMtime {
                flushed = true
                break
            }
        }

        if !wasRunning {
            let quit = Process()
            quit.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
            quit.arguments = ["-e", "tell application \"Google Chrome\" to quit"]
            quit.standardOutput = FileHandle.nullDevice
            quit.standardError = FileHandle.nullDevice
            try? quit.run()
            quit.waitUntilExit()
            // Quitting flushes Chrome's in-memory SQLite cookie store immediately.
            let flushDeadline = Date().addingTimeInterval(5)
            while !flushed && Date() < flushDeadline {
                Thread.sleep(forTimeInterval: 0.5)
                if let attrs = try? FileManager.default.attributesOfItem(atPath: chromeCookies.path),
                   let mtime = attrs[.modificationDate] as? Date,
                   mtime > preMtime {
                    flushed = true
                    break
                }
            }
        }
        return flushed
    }

    private static func parseStructuredStdout(_ outText: String) -> (cachePath: String?, errorMessage: String?) {
        guard !outText.isEmpty else { return (nil, nil) }
        var root: [String: Any]?
        if let direct = try? JSONSerialization.jsonObject(with: Data(outText.utf8)) as? [String: Any] {
            root = direct
        } else {
            for line in outText.split(whereSeparator: \.isNewline).reversed() {
                let candidate = line.trimmingCharacters(in: .whitespaces)
                if candidate.hasPrefix("{"),
                   let parsed = try? JSONSerialization.jsonObject(with: Data(candidate.utf8)) as? [String: Any] {
                    root = parsed
                    break
                }
            }
        }
        guard let root else { return (nil, nil) }

        let dataObj = root["data"] as? [String: Any]
        let cachePath = (dataObj?["cache_path"] as? String) ?? (root["cache_path"] as? String)

        var errorMessage: String?
        if let errObj = root["error"] as? [String: Any] {
            let msg = (errObj["message"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
            let reason = (errObj["auth_reason"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
            if let msg, !msg.isEmpty {
                if let reason, !reason.isEmpty, !msg.lowercased().contains(reason.lowercased()) {
                    errorMessage = "\(msg) (\(reason))"
                } else {
                    errorMessage = msg
                }
            } else if let reason, !reason.isEmpty {
                errorMessage = reason
            }
        } else if let errStr = root["error"] as? String {
            let trimmed = errStr.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                errorMessage = trimmed
            }
        }

        return (cachePath, errorMessage)
    }

    private static func decodePercentEncodedIfNeeded(_ raw: String) -> String {
        guard raw.contains("%") else { return raw }
        let normalized = raw.replacingOccurrences(of: "+", with: " ")
        return normalized.removingPercentEncoding ?? raw
    }

    private static func sanitizeErrorSnippet(_ raw: String) -> String {
        let singleLine = raw
            .replacingOccurrences(of: "\r", with: " ")
            .replacingOccurrences(of: "\n", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let decodedSingleLine = Self.decodePercentEncodedIfNeeded(singleLine)
        let candidates = [singleLine.lowercased(), decodedSingleLine.lowercased()]

        let sensitiveSubstrings = [
            "__secure-1psid",
            "__secure-1psidts",
            "__secure-1psidcc",
            "__secure-3psid",
            "cookie=",
            "cookie:",
            "set-cookie",
            "authorization",
            "bearer",
            "x-goog-api-key",
            "sapisid",
            "snlm0e",
            "sid=",
            "hsid=",
            "ssid=",
            "apisid=",
            "token=",
            "secret=",
            "password=",
            "api_key=",
            "apikey=",
        ]
        if candidates.contains(where: { text in sensitiveSubstrings.contains(where: { text.contains($0) }) }) {
            return "Cookie refresh CLI failed (output redacted for privacy)"
        }

        let rawAssignmentPattern = #"(?i)\b[a-z0-9_.-]{2,}\s*=\s*[A-Za-z0-9_\-./+=%]{24,}"# // raw long cookie/token assignment
        if let regex = try? NSRegularExpression(pattern: rawAssignmentPattern) {
            for candidate in candidates {
                if regex.firstMatch(in: candidate, range: NSRange(candidate.startIndex..., in: candidate)) != nil {
                    return "Cookie refresh CLI failed (output redacted for privacy)"
                }
            }
        }

        return String(singleLine.prefix(200))
    }

    public static func formatHeadlessLogLine(for status: CookieRefreshStatus) -> String {
        let ts = status.checkedAt ?? Self.isoTimestamp()
        let mode = status.mode ?? "once"
        let verified = status.verified ?? false
        let pid = status.pid ?? Int(ProcessInfo.processInfo.processIdentifier)
        var line = "[\(ts)] cookie-refresh mode=\(mode) ok=\(status.ok) verified=\(verified) pid=\(pid)"
        if let err = status.error, !err.isEmpty {
            line += " error=\(sanitizeErrorSnippet(err))"
        }
        return line
    }

    public static func runOnceHeadlessSync() -> Int32 {
        let status = CookieRefreshService().runOnceSync(mode: "once")
        let line = formatHeadlessLogLine(for: status) + "\n"
        if status.ok {
            fputs(line, stdout)
            fflush(stdout)
        } else {
            fputs(line, stderr)
            fflush(stderr)
        }
        return status.ok ? 0 : 1
    }

    private func writeReceipt(_ status: CookieRefreshStatus) {
        do {
            let data = try SecureFileIO.sharedJSONEncoder.encode(status)
            try SecureFileIO.writeAtomicPrivateFile(data, to: statusFileURL)
        } catch {
            let msg = "[CookieRefreshService] failed to write receipt: \(error.localizedDescription)\n"
            fputs(msg, stderr)
        }
    }
}
