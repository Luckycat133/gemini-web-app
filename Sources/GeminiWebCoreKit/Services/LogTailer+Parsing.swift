import Foundation

extension LogTailer {
    private static let plainLineRules: [(needles: [StaticString], level: LogLevel, category: String)] = [
        (["[APPROVED]"], .success, "approver"),
        (["[UNVERIFIED]", "tree_truncated", "Refusing auto-approval", "model_downgraded_to_helium", "AUTO-HEAL"], .warning, "approver"),
        (["Suppressed post-emission"], .warning, "gateway"),
        (["gateway_request_error"], .error, "gateway"),
        (["tool_amnesia", "tool-amnesia"], .warning, "tool_amnesia"),
        (["Retrying canned refusal", "canned_refusal", "Retrying refusal"], .warning, "canned_refusal"),
        (["gateway_slow_request"], .warning, "slow_request"),
        (["gateway_request_cancelled"], .warning, "cancelled"),
        (["processSession continuation rejected"], .warning, "process_session"),
    ]

    public func parse(line: String, index: Int, source: LogSource) -> ParsedLogEntry {
        let trimmed = fastTrimWhitespace(line)
        if let loguru = parseLoguruLine(trimmed, index: index, source: source, rawLine: line) { return loguru }
        if let stdlib = parseStdlibLoggingLine(trimmed, index: index, source: source, rawLine: line) { return stdlib }

        let (ts, body) = extractLeadingBracketTimestamp(from: trimmed)
        func entry(_ level: LogLevel, _ category: String) -> ParsedLogEntry {
            ParsedLogEntry(id: index, source: source, timestamp: ts, level: level, category: category, message: body, rawLine: line)
        }

        for rule in Self.plainLineRules where rule.needles.contains(where: { utf8Contains(body, $0) }) {
            return entry(rule.level, rule.category)
        }
        if utf8Contains(body, "Retrying confirmed") || utf8Contains(body, "Retrying Gemini Web request") {
            return entry(.warning, utf8Contains(body, "process_session") ? "process_session" : source.rawValue)
        }
        if utf8Contains(body, "Chat retries exhausted") || utf8Contains(body, "[FAILED]")
            || utf8Contains(body, "ERROR") || utf8Contains(body, "failed:") || utf8Contains(body, "失败") {
            return entry(.error, source.rawValue)
        }
        if body.hasPrefix("WARNING:") || utf8Contains(body, "unavailable") || utf8Contains(body, "access denied")
            || utf8Contains(body, "handshake_retry") || utf8Contains(body, "poll_reconnect") {
            let cat = utf8Contains(body, "Web Task") ? "web_task_approvals" : (utf8Contains(body, "process_session") ? "process_session" : source.rawValue)
            return entry(.warning, cat)
        }
        if utf8Contains(body, "listening on http://") || body.hasPrefix("gemini-auto-approve v") {
            return entry(.success, "lifecycle")
        }
        return entry(.info, source.rawValue)
    }

    private func parseLoguruLine(_ trimmed: String, index: Int, source: LogSource, rawLine: String) -> ParsedLogEntry? {
        guard let firstSep = utf8Index(of: " | ", in: trimmed, from: trimmed.startIndex) else { return nil }
        let afterFirst = trimmed.index(firstSep, offsetBy: 3)
        guard let secondSep = utf8Index(of: " | ", in: trimmed, from: afterFirst),
              let level = mapKnownLevel(fastTrimSlice(trimmed[afterFirst..<secondSep]))
        else { return nil }

        let ts = extractClockTime(from: trimmed[..<firstSep])
        let restStart = trimmed.index(secondSep, offsetBy: 3)
        let (cat, msg): (String, String) = if let dash = utf8Index(of: " - ", in: trimmed, from: restStart) {
            (String(fastTrimSlice(trimmed[restStart..<dash])), String(fastTrimSlice(trimmed[trimmed.index(dash, offsetBy: 3)...])))
        } else {
            (source.displayName, String(trimmed[restStart...]))
        }
        return ParsedLogEntry(id: index, source: source, timestamp: ts, level: level, category: cat, message: msg, rawLine: rawLine)
    }

    private func parseStdlibLoggingLine(_ trimmed: String, index: Int, source: LogSource, rawLine: String) -> ParsedLogEntry? {
        let utf8 = trimmed.utf8
        guard utf8.count >= 24, utf8[utf8.startIndex] >= 48, utf8[utf8.startIndex] <= 57,
              let firstSpace = trimmed.firstIndex(where: \.isWhitespace), isDateYYYYMMDD(trimmed[..<firstSpace])
        else { return nil }

        let afterDate = trimmed[firstSpace...].drop(while: \.isWhitespace)
        guard let secondSpace = afterDate.firstIndex(where: \.isWhitespace), isClockHHMMSS(afterDate[..<secondSpace]) else { return nil }

        let afterTime = afterDate[secondSpace...].drop(while: \.isWhitespace)
        guard let thirdSpace = afterTime.firstIndex(where: \.isWhitespace),
              let level = mapKnownLevel(afterTime[..<thirdSpace])
        else { return nil }

        let restSlice = afterTime[thirdSpace...].drop(while: \.isWhitespace)
        guard !restSlice.isEmpty else { return nil }

        let (cat, msg): (String, String) = {
            if let colonIdx = utf8Index(of: ": ", in: trimmed, from: restSlice.startIndex) {
                let candidateCat = trimmed[restSlice.startIndex..<colonIdx]
                if !candidateCat.isEmpty && !candidateCat.contains(where: \.isWhitespace) {
                    return (String(candidateCat), String(fastTrimSlice(trimmed[trimmed.index(colonIdx, offsetBy: 2)...])))
                }
            }
            return (source.rawValue, String(restSlice))
        }()
        return ParsedLogEntry(id: index, source: source, timestamp: String(afterDate[..<secondSpace].prefix(8)), level: level, category: cat, message: msg, rawLine: rawLine)
    }

    private func extractLeadingBracketTimestamp(from raw: String) -> (timestamp: String?, body: String) {
        guard raw.utf8.first == 91, let closeIdx = raw.firstIndex(of: "]") else { return (nil, raw) }
        let inner = raw[raw.index(after: raw.startIndex)..<closeIdx]
        guard let spaceIdx = inner.firstIndex(of: " ") else { return (nil, raw) }
        let datePart = inner[..<spaceIdx]
        let timePart = inner[inner.index(after: spaceIdx)...].drop(while: { $0 == " " })
        let afterBracket = raw[raw.index(after: closeIdx)...]
        guard !timePart.contains(" "), isDateYYYYMMDD(datePart), isClockHHMMSS(timePart),
              afterBracket.isEmpty || afterBracket.first?.isWhitespace == true
        else { return (nil, raw) }
        return (String(timePart.prefix(8)), String(fastTrimSlice(afterBracket)))
    }

    @inline(__always)
    private func utf8Contains(_ haystack: String, _ needle: StaticString) -> Bool {
        utf8Index(of: needle, in: haystack, from: haystack.startIndex) != nil
    }

    private func utf8Index(of needle: StaticString, in haystack: String, from start: String.Index) -> String.Index? {
        let h = haystack.utf8, nCount = needle.utf8CodeUnitCount
        guard nCount > 0 else { return start }
        let avail = h.distance(from: start, to: h.endIndex)
        guard avail >= nCount else { return nil }
        return needle.withUTF8Buffer { n in
            let first = n[0]
            var i = start
            for _ in 0...(avail - nCount) {
                if h[i] == first {
                    var hi = h.index(after: i)
                    var ok = true
                    for j in 1..<nCount {
                        if h[hi] != n[j] { ok = false; break }
                        hi = h.index(after: hi)
                    }
                    if ok { return i }
                }
                i = h.index(after: i)
            }
            return nil
        }
    }

    @inline(__always)
    private func fastTrimSlice(_ s: Substring) -> Substring {
        let utf8 = s.utf8
        var start = utf8.startIndex, end = utf8.endIndex
        while start < end {
            let b = utf8[start]
            if b == 32 || b == 9 || b == 10 || b == 13 { start = utf8.index(after: start) } else { break }
        }
        while end > start {
            let prev = utf8.index(before: end)
            let b = utf8[prev]
            if b == 32 || b == 9 || b == 10 || b == 13 { end = prev } else { break }
        }
        return s[start..<end]
    }

    private func fastTrimWhitespace(_ s: String) -> String {
        guard let first = s.utf8.first, let last = s.utf8.last else { return s }
        return (first > 32 && first < 127 && last > 32 && last < 127) ? s : String(fastTrimSlice(s[...]))
    }

    private func isDateYYYYMMDD(_ s: Substring) -> Bool {
        let u = s.utf8
        guard u.count == 10 else { return false }
        var idx = u.startIndex
        for pos in 0..<10 {
            let b = u[idx]
            if (pos == 4 || pos == 7) ? (b != 45) : (b < 48 || b > 57) { return false }
            idx = u.index(after: idx)
        }
        return true
    }

    private func isClockHHMMSS(_ s: Substring) -> Bool {
        let u = s.utf8
        guard u.count >= 8 else { return false }
        var idx = u.startIndex
        for pos in 0..<8 {
            let b = u[idx]
            if (pos == 2 || pos == 5) ? (b != 58) : (b < 48 || b > 57) { return false }
            idx = u.index(after: idx)
        }
        if u.count > 8 {
            let sep = u[idx]
            guard (sep == 46 || sep == 44), u.count > 9 else { return false }
            idx = u.index(after: idx)
            while idx < u.endIndex {
                if u[idx] < 48 || u[idx] > 57 { return false }
                idx = u.index(after: idx)
            }
        }
        return true
    }

    private func extractClockTime(from raw: Substring) -> String {
        let trimmed = fastTrimSlice(raw)
        if let sp = trimmed.firstIndex(of: " ") {
            let after = trimmed[trimmed.index(after: sp)...].drop(while: { $0 == " " })
            if !after.isEmpty { return String(after.prefix(8)) }
        }
        return String(trimmed.prefix(8))
    }

    private func mapKnownLevel(_ token: Substring) -> LogLevel? {
        switch token {
        case "DEBUG", "TRACE": .debug
        case "INFO": .info
        case "SUCCESS": .success
        case "WARNING", "WARN": .warning
        case "ERROR", "CRITICAL": .error
        default:
            switch token.uppercased() {
            case "DEBUG", "TRACE": .debug
            case "INFO": .info
            case "SUCCESS": .success
            case "WARNING", "WARN": .warning
            case "ERROR", "CRITICAL": .error
            default: nil
            }
        }
    }
}
