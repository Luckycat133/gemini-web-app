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

    public init(
        cliURL: URL? = nil,
        statusFileURL: URL? = nil,
        cookieCacheURL: URL? = nil,
        freshnessSeconds: TimeInterval = 50 * 60,
        timeoutSeconds: TimeInterval = 90,
        killGraceSeconds: TimeInterval = 3,
        environment: [String: String]? = nil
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
        let nowISO = ISO8601DateFormatter().string(from: Date())
        let pid = Int(ProcessInfo.processInfo.processIdentifier)

        guard FileManager.default.isExecutableFile(atPath: cliURL.path) else {
            let status = CookieRefreshStatus(
                checkedAt: nowISO,
                mode: mode,
                ok: false,
                pid: pid,
                verified: false,
                error: "gemini-web-cli not found at \(cliURL.path)"
            )
            writeReceipt(status)
            return status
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
            private var _timedOut = false
            private var _sigkillWork: DispatchWorkItem?
            var outData = Data()
            var errData = Data()

            func markTimedOutAndScheduleKill(_ item: DispatchWorkItem) {
                lock.lock()
                _timedOut = true
                _sigkillWork = item
                lock.unlock()
            }

            func cancelKill() {
                lock.lock()
                let item = _sigkillWork
                _sigkillWork = nil
                lock.unlock()
                item?.cancel()
            }

            var timedOut: Bool {
                lock.lock()
                defer { lock.unlock() }
                return _timedOut
            }
        }

        let state = RunState()
        let killQueue = DispatchQueue.global(qos: .utility)
        let timeoutSec = self.timeoutSeconds
        let graceSec = self.killGraceSeconds

        let timeoutWork = DispatchWorkItem {
            guard proc.isRunning else { return }
            let childPID = proc.processIdentifier
            let killItem = DispatchWorkItem {
                if proc.isRunning && childPID > 0 {
                    kill(childPID, SIGKILL)
                }
            }
            state.markTimedOutAndScheduleKill(killItem)
            proc.terminate()
            killQueue.asyncAfter(deadline: .now() + graceSec, execute: killItem)
        }

        do {
            try proc.run()
            killQueue.asyncAfter(deadline: .now() + timeoutSec, execute: timeoutWork)

            let group = DispatchGroup()
            group.enter()
            DispatchQueue.global(qos: .userInitiated).async {
                state.outData = (try? outPipe.fileHandleForReading.readToEnd()) ?? Data()
                group.leave()
            }
            group.enter()
            DispatchQueue.global(qos: .userInitiated).async {
                state.errData = (try? errPipe.fileHandleForReading.readToEnd()) ?? Data()
                group.leave()
            }

            group.wait()
            proc.waitUntilExit()
            timeoutWork.cancel()
            state.cancelKill()
        } catch {
            timeoutWork.cancel()
            state.cancelKill()
            let status = CookieRefreshStatus(
                checkedAt: nowISO,
                mode: mode,
                ok: false,
                pid: pid,
                verified: false,
                error: error.localizedDescription
            )
            writeReceipt(status)
            return status
        }

        let outText = String(decoding: state.outData, as: UTF8.self)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let errText = String(decoding: state.errData, as: UTF8.self)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let parsedStdout = Self.parseStructuredStdout(outText)

        let timedOut = state.timedOut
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

        let status = CookieRefreshStatus(
            checkedAt: ISO8601DateFormatter().string(from: Date()),
            mode: mode,
            ok: ok,
            pid: pid,
            verified: ok && cacheUpdated,
            error: sanitizedErr
        )
        writeReceipt(status)
        return status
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

    private static func sanitizeErrorSnippet(_ raw: String) -> String {
        let singleLine = raw
            .replacingOccurrences(of: "\r", with: " ")
            .replacingOccurrences(of: "\n", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let lower = singleLine.lowercased()
        if lower.contains("__secure-1psid") || lower.contains("cookie:") || lower.contains("authorization:") || lower.contains("bearer ") {
            return "Cookie refresh CLI failed (output redacted for privacy)"
        }
        return String(singleLine.prefix(200))
    }

    public static func runOnceHeadlessSync() -> Int32 {
        let status = CookieRefreshService().runOnceSync(mode: "once")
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
