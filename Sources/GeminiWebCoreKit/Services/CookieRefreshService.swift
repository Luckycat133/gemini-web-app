import Foundation
import Darwin

public struct CookieRefreshService: Sendable {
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
        guard let data = try? Data(contentsOf: statusFileURL) else { return nil }
        return try? JSONDecoder().decode(CookieRefreshStatus.self, from: data)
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
        let nowISO = ISO8601DateFormatter().string(from: Date())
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

        let proc = Process()
        proc.executableURL = cliURL
        proc.arguments = ["refresh-cookies"]
        var env = environmentOverride ?? ProcessInfo.processInfo.environment
        let homePath = FileManager.default.homeDirectoryForCurrentUser.path
        let defaultPath = "\(homePath)/.local/bin:/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin"
        env["PATH"] = env["PATH"].map { "\($0):\(defaultPath)" } ?? defaultPath
        proc.environment = env

        let outPipe = Pipe()
        let errPipe = Pipe()
        proc.standardInput = FileHandle.nullDevice
        proc.standardOutput = outPipe
        proc.standardError = errPipe

        final class RunState: @unchecked Sendable {
            private let lock = NSLock()
            private var _finished = false
            private var _timedOut = false
            private var _sigkillWork: DispatchWorkItem?
            private var _outClosed = false
            private var _errClosed = false
            private var _outData = Data()
            private var _errData = Data()

            func beginTimeout(isRunning: () -> Bool, killItem: DispatchWorkItem) -> Bool {
                lock.lock()
                defer { lock.unlock() }
                guard !_finished, isRunning() else { return false }
                _timedOut = true
                _sigkillWork = killItem
                return true
            }

            func markFinished() -> Bool {
                lock.lock()
                _finished = true
                let item = _sigkillWork
                _sigkillWork = nil
                let wasTimedOut = _timedOut
                lock.unlock()
                item?.cancel()
                return wasTimedOut
            }

            var isFinished: Bool {
                lock.lock()
                defer { lock.unlock() }
                return _finished
            }

            func appendOut(_ chunk: Data) {
                lock.lock()
                _outData.append(chunk)
                lock.unlock()
            }

            func appendErr(_ chunk: Data) {
                lock.lock()
                _errData.append(chunk)
                lock.unlock()
            }

            func markOutEOF() -> Bool {
                lock.lock()
                defer { lock.unlock() }
                if _outClosed { return false }
                _outClosed = true
                return true
            }

            func markErrEOF() -> Bool {
                lock.lock()
                defer { lock.unlock() }
                if _errClosed { return false }
                _errClosed = true
                return true
            }

            func snapshotOutputs() -> (out: Data, err: Data) {
                lock.lock()
                defer { lock.unlock() }
                return (_outData, _errData)
            }
        }

        let state = RunState()
        let killQueue = DispatchQueue.global(qos: .utility)
        let timeoutSec = self.timeoutSeconds
        let graceSec = self.killGraceSeconds

        let timeoutWork = DispatchWorkItem {
            let childPID = proc.processIdentifier
            let killItem = DispatchWorkItem {
                if !state.isFinished && proc.isRunning && childPID > 0 {
                    kill(childPID, SIGKILL)
                }
            }
            guard state.beginTimeout(isRunning: { proc.isRunning }, killItem: killItem) else {
                return
            }
            proc.terminate()
            killQueue.asyncAfter(deadline: .now() + graceSec, execute: killItem)
        }

        let timedOut: Bool
        do {
            try proc.run()
            killQueue.asyncAfter(deadline: .now() + timeoutSec, execute: timeoutWork)

            let group = DispatchGroup()
            let outHandle = outPipe.fileHandleForReading
            let errHandle = errPipe.fileHandleForReading
            group.enter()
            group.enter()

            outHandle.readabilityHandler = { handle in
                let chunk = handle.availableData
                if chunk.isEmpty {
                    handle.readabilityHandler = nil
                    if state.markOutEOF() {
                        group.leave()
                    }
                } else {
                    state.appendOut(chunk)
                }
            }
            errHandle.readabilityHandler = { handle in
                let chunk = handle.availableData
                if chunk.isEmpty {
                    handle.readabilityHandler = nil
                    if state.markErrEOF() {
                        group.leave()
                    }
                } else {
                    state.appendErr(chunk)
                }
            }

            proc.waitUntilExit()
            timeoutWork.cancel()
            timedOut = state.markFinished()

            // Bound pipe drain after termination so inherited grandchild FDs cannot deadlock runOnceSync().
            if group.wait(timeout: .now() + 1.0) == .timedOut {
                outHandle.readabilityHandler = nil
                errHandle.readabilityHandler = nil
                if state.markOutEOF() {
                    group.leave()
                }
                if state.markErrEOF() {
                    group.leave()
                }
            }
        } catch {
            timeoutWork.cancel()
            _ = state.markFinished()
            outPipe.fileHandleForReading.readabilityHandler = nil
            errPipe.fileHandleForReading.readabilityHandler = nil
            return CookieRefreshStatus(
                checkedAt: nowISO,
                mode: mode,
                ok: false,
                pid: pid,
                verified: false,
                error: error.localizedDescription
            )
        }

        let outputs = state.snapshotOutputs()
        let outText = String(decoding: outputs.out, as: UTF8.self)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let errText = String(decoding: outputs.err, as: UTF8.self)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let parsedStdout = Self.parseStructuredStdout(outText)

        let ok = !timedOut && (proc.terminationStatus == 0)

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
            let formatted = timeoutSec >= 1.0
                ? "\(Int(timeoutSec.rounded()))s"
                : String(format: "%.1fs", timeoutSec)
            sanitizedErr = "Cookie refresh timed out after \(formatted)"
        } else if let structuredErr = parsedStdout.errorMessage, !structuredErr.isEmpty {
            sanitizedErr = Self.sanitizeErrorSnippet(structuredErr)
        } else if !errText.isEmpty {
            sanitizedErr = Self.sanitizeErrorSnippet(errText)
        } else if !outText.isEmpty {
            sanitizedErr = Self.sanitizeErrorSnippet(outText)
        } else {
            sanitizedErr = "exit \(proc.terminationStatus)"
        }

        return CookieRefreshStatus(
            checkedAt: ISO8601DateFormatter().string(from: Date()),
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
        ]
        if candidates.contains(where: { text in sensitiveSubstrings.contains(where: { text.contains($0) }) }) {
            return "Cookie refresh CLI failed (output redacted for privacy)"
        }

        let rawAssignmentPatterns = [
            #"(?i)\b[a-z0-9_.-]{2,}\s*=\s*[A-Za-z0-9_\-./+=%]{24,}"#, // raw long cookie/token assignment
        ]
        for candidate in candidates {
            for pattern in rawAssignmentPatterns {
                if let regex = try? NSRegularExpression(pattern: pattern),
                   regex.firstMatch(in: candidate, range: NSRange(candidate.startIndex..., in: candidate)) != nil {
                    return "Cookie refresh CLI failed (output redacted for privacy)"
                }
            }
        }

        return String(singleLine.prefix(200))
    }

    public static func formatHeadlessLogLine(for status: CookieRefreshStatus) -> String {
        let ts = status.checkedAt ?? ISO8601DateFormatter().string(from: Date())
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
        let dir = statusFileURL.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        if let data = try? encoder.encode(status) {
            try? data.write(to: statusFileURL, options: [.atomic])
            try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: statusFileURL.path)
        }
    }
}
