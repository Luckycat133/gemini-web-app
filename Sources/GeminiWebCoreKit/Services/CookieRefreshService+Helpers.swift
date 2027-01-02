import Foundation

extension CookieRefreshService {
    /// When Chrome is closed or hasn't visited gemini.google.com recently, Google's DBSC rotation
    /// rejects the stale __Secure-1PSIDTS on disk. Silently wake Chrome in background (-g) to
    /// refresh Default/Cookies, then quit Chrome if we launched it.
    static func defaultWakeChromeForStaleCookies() -> Bool {
        let chromeCookies = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/Google/Chrome/Default/Cookies")
        guard let preAttrs = try? FileManager.default.attributesOfItem(atPath: chromeCookies.path),
              let preMtime = preAttrs[.modificationDate] as? Date
        else {
            return false
        }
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

    static func parseStructuredStdout(_ outText: String) -> (cachePath: String?, errorMessage: String?) {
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

    private static let rawAssignmentRegex = try! NSRegularExpression(
        pattern: #"(?i)\b[a-z0-9_.-]{2,}\s*=\s*[A-Za-z0-9_\-./+=%]{24,}"#
    )

    private static let plainSensitiveTokens: [[UInt8]] = [
        Array("authorization".utf8),
        Array("bearer".utf8),
        Array("sapisid".utf8),
        Array("snlm0e".utf8),
    ]

    private static let delimitedSensitiveTokens: [[UInt8]] = [
        Array("__secure-1psid".utf8),
        Array("__secure-1psidts".utf8),
        Array("__secure-1psidcc".utf8),
        Array("__secure-3psid".utf8),
        Array("cookie=".utf8),
        Array("cookie:".utf8),
        Array("set-cookie".utf8),
        Array("x-goog-api-key".utf8),
        Array("sid=".utf8),
        Array("hsid=".utf8),
        Array("ssid=".utf8),
        Array("apisid=".utf8),
        Array("token=".utf8),
        Array("secret=".utf8),
        Array("password=".utf8),
        Array("api_key=".utf8),
        Array("apikey=".utf8),
    ]

    private static func bytesContain(_ haystack: [UInt8], _ needle: [UInt8]) -> Bool {
        let hCount = haystack.count
        let nCount = needle.count
        guard nCount > 0, hCount >= nCount else { return false }
        let first = needle[0]
        let limit = hCount - nCount
        for i in 0...limit where haystack[i] == first {
            var matched = true
            for j in 1..<nCount where haystack[i + j] != needle[j] {
                matched = false
                break
            }
            if matched { return true }
        }
        return false
    }

    private static func containsSensitiveToken(_ raw: String) -> (sensitive: Bool, hasEquals: Bool) {
        var lower: [UInt8] = []
        lower.reserveCapacity(raw.utf8.count)
        var hasDelim = false
        var hasEquals = false
        for b in raw.utf8 {
            if b == 61 { hasEquals = true; hasDelim = true }        // '='
            else if b == 58 || b == 45 || b == 95 { hasDelim = true } // ':', '-', '_'
            lower.append((b >= 65 && b <= 90) ? b + 32 : b)
        }
        for tok in plainSensitiveTokens where bytesContain(lower, tok) {
            return (true, hasEquals)
        }
        if hasDelim {
            for tok in delimitedSensitiveTokens where bytesContain(lower, tok) {
                return (true, hasEquals)
            }
        }
        return (false, hasEquals)
    }

    static func sanitizeErrorSnippet(_ raw: String) -> String {
        let utf8 = raw.utf8
        var hasNewline = false
        var hasPercent = false
        for b in utf8 {
            if b == 13 || b == 10 { hasNewline = true }
            else if b == 37 { hasPercent = true }
        }
        let cleaned = hasNewline
            ? raw.replacingOccurrences(of: "\r", with: " ").replacingOccurrences(of: "\n", with: " ")
            : raw
        let singleLine: String
        if let first = cleaned.utf8.first, let last = cleaned.utf8.last,
           first > 32 && first < 127 && last > 32 && last < 127 {
            singleLine = cleaned
        } else {
            singleLine = cleaned.trimmingCharacters(in: .whitespacesAndNewlines)
        }

        let firstScan = containsSensitiveToken(singleLine)
        if firstScan.sensitive {
            return "Cookie refresh CLI failed (output redacted for privacy)"
        }

        var decodedSingleLine: String?
        var anyEquals = firstScan.hasEquals
        if hasPercent {
            let decoded = Self.decodePercentEncodedIfNeeded(singleLine)
            if decoded != singleLine {
                let secondScan = containsSensitiveToken(decoded)
                if secondScan.sensitive {
                    return "Cookie refresh CLI failed (output redacted for privacy)"
                }
                anyEquals = anyEquals || secondScan.hasEquals
                decodedSingleLine = decoded
            }
        }

        if anyEquals {
            if rawAssignmentRegex.firstMatch(in: singleLine, range: NSRange(singleLine.startIndex..., in: singleLine)) != nil {
                return "Cookie refresh CLI failed (output redacted for privacy)"
            }
            if let decoded = decodedSingleLine,
               rawAssignmentRegex.firstMatch(in: decoded, range: NSRange(decoded.startIndex..., in: decoded)) != nil {
                return "Cookie refresh CLI failed (output redacted for privacy)"
            }
        }

        if singleLine.utf8.count <= 200 {
            return singleLine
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
}
