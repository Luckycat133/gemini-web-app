import Darwin
import Foundation

public struct CookieRefreshService: Sendable {
    static func isoTimestamp(_ date: Date = Date()) -> String { date.ISO8601Format() }

    public let cliURL: URL
    public let statusFileURL: URL
    public let cookieCacheURL: URL
    private let freshnessSeconds: TimeInterval
    private let timeoutSeconds: TimeInterval
    private let killGraceSeconds: TimeInterval
    private let environmentOverride: [String: String]?
    private let chromeWakeHandler: (@Sendable () -> Bool)?

    public init(
        cliURL: URL? = nil, statusFileURL: URL? = nil, cookieCacheURL: URL? = nil,
        freshnessSeconds: TimeInterval = 50 * 60, timeoutSeconds: TimeInterval = 90, killGraceSeconds: TimeInterval = 3,
        environment: [String: String]? = nil, chromeWakeHandler: (@Sendable () -> Bool)? = nil
    ) {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let env = environment ?? ProcessInfo.processInfo.environment
        self.cliURL = cliURL ?? home.appendingPathComponent(".local/bin/gemini-web-cli")
        self.statusFileURL = statusFileURL ?? home.appendingPathComponent(".local/state/gemini-web-mcp/cookie-refresh/status.json")
        self.cookieCacheURL = Self.resolveCookieCacheURL(explicitURL: cookieCacheURL, environment: env, homeDirectory: home)
        self.freshnessSeconds = freshnessSeconds
        self.timeoutSeconds = max(0.1, timeoutSeconds)
        self.killGraceSeconds = max(0.1, killGraceSeconds)
        self.environmentOverride = environment
        self.chromeWakeHandler = chromeWakeHandler
            ?? (ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil ? nil : Self.defaultWakeChromeForStaleCookies)
    }

    public static func resolveCookieCacheURL(
        explicitURL: URL? = nil,
        environment: [String: String] = ProcessInfo.processInfo.environment,
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser
    ) -> URL {
        if let explicitURL { return explicitURL }
        if let raw = environment["GEMINI_COOKIE_PATH"]?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty {
            return normalizeCachePath(raw)
        }
        return homeDirectory.appendingPathComponent(".local/state/gemini-web-mcp/cookies/.cli_browser_session.json")
    }

    private static func normalizeCachePath(_ raw: String) -> URL {
        let url = URL(fileURLWithPath: (raw as NSString).expandingTildeInPath)
        var isDir: ObjCBool = false
        if FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir) {
            return isDir.boolValue ? url.appendingPathComponent(".cli_browser_session.json") : url
        }
        return url.pathExtension.lowercased() == "json" ? url : url.appendingPathComponent(".cli_browser_session.json")
    }

    public func readLastStatus() -> CookieRefreshStatus? {
        guard let data = try? SecureFileIO.readRegularFileNoFollow(statusFileURL) else { return nil }
        return try? SecureFileIO.sharedJSONDecoder.decode(CookieRefreshStatus.self, from: data)
    }

    public func cookieCacheInfo() -> (fresh: Bool, modifiedAt: Date?) { cookieCacheInfo(at: cookieCacheURL) }

    private func cookieCacheInfo(at url: URL) -> (fresh: Bool, modifiedAt: Date?) {
        guard let modified = (try? FileManager.default.attributesOfItem(atPath: url.path))?[.modificationDate] as? Date else { return (false, nil) }
        let age = Date().timeIntervalSince(modified)
        return (age >= 0 && age <= freshnessSeconds, modified)
    }

    public func runOnce(mode: String = "once") async -> CookieRefreshStatus {
        await withCheckedContinuation { c in DispatchQueue.global(qos: .userInitiated).async { c.resume(returning: self.runOnceSync(mode: mode)) } }
    }

    public func runOnceSync(mode: String = "once") -> CookieRefreshStatus {
        var status = executeCLIRefresh(mode: mode)
        if !status.ok, status.error?.contains("BROWSER_COOKIE_AUTH_REJECTED") == true, chromeWakeHandler?() == true {
            status = executeCLIRefresh(mode: mode)
        }
        do { try SecureFileIO.writeAtomicPrivateFile(try SecureFileIO.sharedJSONEncoder.encode(status), to: statusFileURL) }
        catch { fputs("[CookieRefreshService] failed to write receipt: \(error.localizedDescription)\n", stderr) }
        return status
    }

    private func executeCLIRefresh(mode: String) -> CookieRefreshStatus {
        let pid = Int(ProcessInfo.processInfo.processIdentifier)
        guard FileManager.default.isExecutableFile(atPath: cliURL.path) else {
            return CookieRefreshStatus(checkedAt: Self.isoTimestamp(), mode: mode, ok: false, pid: pid, verified: false, error: "gemini-web-cli not found at \(cliURL.path)")
        }
        let startedAt = Date()
        let preRunMtime = cookieCacheInfo(at: cookieCacheURL).modifiedAt
        var env = environmentOverride ?? ProcessInfo.processInfo.environment
        let homePath = env["HOME"] ?? FileManager.default.homeDirectoryForCurrentUser.path
        let defaultPath = "\(homePath)/.local/bin:/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin"
        env["PATH"] = env["PATH"].map { "\($0):\(defaultPath)" } ?? defaultPath

        let exec = BoundedProcessRunner.runSync(executable: cliURL.path, arguments: ["refresh-cookies"], environment: env, timeoutSeconds: timeoutSeconds, killGraceSeconds: killGraceSeconds, launchFailureExitCode: -1)
        if let launchError = exec.launchError {
            return CookieRefreshStatus(checkedAt: Self.isoTimestamp(), mode: mode, ok: false, pid: pid, verified: false, error: launchError)
        }
        let outText = exec.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
        let errText = exec.stderr.trimmingCharacters(in: .whitespacesAndNewlines)
        let parsed = Self.parseStructuredStdout(outText)
        let ok = !exec.timedOut && exec.exitCode == 0

        let targetURL = parsed.cachePath?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty.map(Self.normalizeCachePath) ?? cookieCacheURL
        let cache = cookieCacheInfo(at: targetURL)
        let cacheUpdated = cache.fresh && (cache.modifiedAt.map { post in
            targetURL.standardizedFileURL == cookieCacheURL.standardizedFileURL ? (preRunMtime.map { post > $0 } ?? true) : (post >= startedAt.addingTimeInterval(-1.0))
        } ?? false)

        let sanitizedErr: String? = if ok { nil }
        else if exec.timedOut {
            "Cookie refresh timed out after \(timeoutSeconds >= 1.0 ? "\(Int(timeoutSeconds.rounded()))s" : String(format: "%.1fs", timeoutSeconds))"
        } else if let s = parsed.errorMessage, !s.isEmpty { Self.sanitizeErrorSnippet(s) }
        else if !errText.isEmpty { Self.sanitizeErrorSnippet(errText) }
        else if !outText.isEmpty { Self.sanitizeErrorSnippet(outText) }
        else { "exit \(exec.exitCode)" }

        return CookieRefreshStatus(checkedAt: Self.isoTimestamp(), mode: mode, ok: ok, pid: pid, verified: ok && cacheUpdated, error: sanitizedErr)
    }

    public static func runOnceHeadlessSync() -> Int32 {
        let status = CookieRefreshService().runOnceSync(mode: "once")
        fputs(formatHeadlessLogLine(for: status) + "\n", status.ok ? stdout : stderr)
        if status.ok { fflush(stdout) }
        return status.ok ? 0 : 1
    }

    static func defaultWakeChromeForStaleCookies() -> Bool {
        let chromeCookies = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/Google/Chrome/Default/Cookies")
        func cookieMtime() -> Date? { (try? FileManager.default.attributesOfItem(atPath: chromeCookies.path))?[.modificationDate] as? Date }
        guard let preMtime = cookieMtime(), Date().timeIntervalSince(preMtime) >= 45 else { return false }

        let pgrep = BoundedProcessRunner.runSync(executable: "/usr/bin/pgrep", arguments: ["-x", "Google Chrome"], timeoutSeconds: 5)
        let wasRunning = (pgrep.launchError != nil) || (pgrep.exitCode == 0)
        guard BoundedProcessRunner.runSync(executable: "/usr/bin/open", arguments: ["-g", "-a", "Google Chrome", "https://gemini.google.com/app"], timeoutSeconds: 10).exitCode == 0 else { return false }

        var flushed = false
        let deadline = Date().addingTimeInterval(wasRunning ? 35 : 14)
        while Date() < deadline {
            Thread.sleep(forTimeInterval: 1.0)
            if let mtime = cookieMtime(), mtime > preMtime { flushed = true; break }
        }
        if !wasRunning {
            _ = BoundedProcessRunner.runSync(executable: "/usr/bin/osascript", arguments: ["-e", "tell application \"Google Chrome\" to quit"], timeoutSeconds: 8)
            let flushDeadline = Date().addingTimeInterval(5)
            while !flushed && Date() < flushDeadline {
                Thread.sleep(forTimeInterval: 0.5)
                if let mtime = cookieMtime(), mtime > preMtime { flushed = true; break }
            }
        }
        return flushed
    }

    static func parseStructuredStdout(_ outText: String) -> (cachePath: String?, errorMessage: String?) {
        guard !outText.isEmpty else { return (nil, nil) }
        var root = (try? JSONSerialization.jsonObject(with: Data(outText.utf8))) as? [String: Any]
        if root == nil {
            for line in outText.split(whereSeparator: \.isNewline).reversed() {
                let c = line.trimmingCharacters(in: .whitespaces)
                if c.hasPrefix("{"), let p = (try? JSONSerialization.jsonObject(with: Data(c.utf8))) as? [String: Any] { root = p; break }
            }
        }
        guard let root else { return (nil, nil) }
        let cachePath = ((root["data"] as? [String: Any])?["cache_path"] as? String) ?? (root["cache_path"] as? String)
        var errorMessage: String?
        if let errObj = root["error"] as? [String: Any] {
            let msg = (errObj["message"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
            let reason = (errObj["auth_reason"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
            if let msg { errorMessage = (reason.map { !msg.lowercased().contains($0.lowercased()) } == true) ? "\(msg) (\(reason!))" : msg }
            else { errorMessage = reason }
        } else {
            errorMessage = (root["error"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
        }
        return (cachePath, errorMessage)
    }

    private static let rawAssignmentRegex = try! NSRegularExpression(pattern: #"(?i)\b[a-z0-9_.-]{2,}\s*=\s*[A-Za-z0-9_\-./+=%]{24,}"#)
    private static let plainSensitiveTokens: [[UInt8]] = ["authorization", "bearer", "sapisid", "snlm0e"].map { Array($0.utf8) }
    private static let delimitedSensitiveTokens: [[UInt8]] = [
        "__secure-1psid", "__secure-1psidts", "__secure-1psidcc", "__secure-3psid",
        "cookie=", "cookie:", "set-cookie", "x-goog-api-key",
        "sid=", "hsid=", "ssid=", "apisid=", "token=", "secret=", "password=", "api_key=", "apikey=",
    ].map { Array($0.utf8) }

    private static func bytesContain(_ haystack: [UInt8], _ needle: [UInt8]) -> Bool {
        guard !needle.isEmpty, haystack.count >= needle.count else { return false }
        let first = needle[0]
        for i in 0...(haystack.count - needle.count) where haystack[i] == first {
            var matched = true
            for j in 1..<needle.count where haystack[i + j] != needle[j] { matched = false; break }
            if matched { return true }
        }
        return false
    }

    private static func containsSensitiveToken(_ raw: String) -> (sensitive: Bool, hasEquals: Bool) {
        var lower: [UInt8] = []
        lower.reserveCapacity(raw.utf8.count)
        var hasDelim = false, hasEquals = false
        for b in raw.utf8 {
            if b == 61 { hasEquals = true; hasDelim = true } else if b == 58 || b == 45 || b == 95 { hasDelim = true }
            lower.append((b >= 65 && b <= 90) ? b + 32 : b)
        }
        if plainSensitiveTokens.contains(where: { bytesContain(lower, $0) }) { return (true, hasEquals) }
        if hasDelim && delimitedSensitiveTokens.contains(where: { bytesContain(lower, $0) }) { return (true, hasEquals) }
        return (false, hasEquals)
    }

    static func sanitizeErrorSnippet(_ raw: String) -> String {
        var hasNewline = false, hasPercent = false
        for b in raw.utf8 { if b == 13 || b == 10 { hasNewline = true } else if b == 37 { hasPercent = true } }
        let cleaned = hasNewline ? raw.replacingOccurrences(of: "\r", with: " ").replacingOccurrences(of: "\n", with: " ") : raw
        let singleLine = (cleaned.utf8.first.map { $0 > 32 && $0 < 127 } == true && cleaned.utf8.last.map { $0 > 32 && $0 < 127 } == true)
            ? cleaned : cleaned.trimmingCharacters(in: .whitespacesAndNewlines)

        let firstScan = containsSensitiveToken(singleLine)
        if firstScan.sensitive { return "Cookie refresh CLI failed (output redacted for privacy)" }
        var decodedSingleLine: String?
        var anyEquals = firstScan.hasEquals
        if hasPercent {
            let decoded = singleLine.replacingOccurrences(of: "+", with: " ").removingPercentEncoding ?? singleLine
            if decoded != singleLine {
                let secondScan = containsSensitiveToken(decoded)
                if secondScan.sensitive { return "Cookie refresh CLI failed (output redacted for privacy)" }
                anyEquals = anyEquals || secondScan.hasEquals
                decodedSingleLine = decoded
            }
        }
        if anyEquals {
            if rawAssignmentRegex.firstMatch(in: singleLine, range: NSRange(singleLine.startIndex..., in: singleLine)) != nil {
                return "Cookie refresh CLI failed (output redacted for privacy)"
            }
            if let d = decodedSingleLine, rawAssignmentRegex.firstMatch(in: d, range: NSRange(d.startIndex..., in: d)) != nil {
                return "Cookie refresh CLI failed (output redacted for privacy)"
            }
        }
        return singleLine.utf8.count <= 200 ? singleLine : String(singleLine.prefix(200))
    }

    public static func formatHeadlessLogLine(for status: CookieRefreshStatus) -> String {
        let ts = status.checkedAt ?? isoTimestamp()
        let pid = status.pid ?? Int(ProcessInfo.processInfo.processIdentifier)
        var line = "[\(ts)] cookie-refresh mode=\(status.mode ?? "once") ok=\(status.ok) verified=\(status.verified ?? false) pid=\(pid)"
        if let err = status.error, !err.isEmpty { line += " error=\(sanitizeErrorSnippet(err))" }
        return line
    }
}

private extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}
