import Foundation

extension LogTailer {
    public func parse(line: String, index: Int, source: LogSource) -> ParsedLogEntry {
        let trimmed = fastTrimWhitespace(line)

        // Loguru format: "2026-12-15 23:22:47.391 | SUCCESS  | gemini_webapi.client:init:346 - Message"
        if let loguru = parseLoguruLine(trimmed, index: index, source: source, rawLine: line) {
            return loguru
        }

        // Python stdlib logging format: "2027-01-01 20:58:56 WARNING gemini_web_gateway.stream_telemetry: message"
        if let stdlibEntry = parseStdlibLoggingLine(trimmed, index: index, source: source, rawLine: line) {
            return stdlibEntry
        }

        // Approver & Gateway plain lines (check errors before warnings)
        let (ts, body) = extractLeadingBracketTimestamp(from: trimmed)

        if utf8Contains(body, "[APPROVED]") {
            return ParsedLogEntry(id: index, source: source, timestamp: ts, level: .success, category: "approver", message: body, rawLine: line)
        }
        if utf8Contains(body, "[UNVERIFIED]") || utf8Contains(body, "tree_truncated")
            || utf8Contains(body, "Refusing auto-approval") || utf8Contains(body, "model_downgraded_to_helium")
            || utf8Contains(body, "AUTO-HEAL") {
            return ParsedLogEntry(id: index, source: source, timestamp: ts, level: .warning, category: "approver", message: body, rawLine: line)
        }
        if utf8Contains(body, "Suppressed post-emission") {
            return ParsedLogEntry(id: index, source: source, timestamp: ts, level: .warning, category: "gateway", message: body, rawLine: line)
        }
        if utf8Contains(body, "gateway_request_error") {
            return ParsedLogEntry(id: index, source: source, timestamp: ts, level: .error, category: "gateway", message: body, rawLine: line)
        }
        if utf8Contains(body, "tool_amnesia") || utf8Contains(body, "tool-amnesia") {
            return ParsedLogEntry(id: index, source: source, timestamp: ts, level: .warning, category: "tool_amnesia", message: body, rawLine: line)
        }
        if utf8Contains(body, "Retrying canned refusal") || utf8Contains(body, "canned_refusal") || utf8Contains(body, "Retrying refusal") {
            return ParsedLogEntry(id: index, source: source, timestamp: ts, level: .warning, category: "canned_refusal", message: body, rawLine: line)
        }
        if utf8Contains(body, "gateway_slow_request") {
            return ParsedLogEntry(id: index, source: source, timestamp: ts, level: .warning, category: "slow_request", message: body, rawLine: line)
        }
        if utf8Contains(body, "gateway_request_cancelled") {
            return ParsedLogEntry(id: index, source: source, timestamp: ts, level: .warning, category: "cancelled", message: body, rawLine: line)
        }
        if utf8Contains(body, "processSession continuation rejected") {
            return ParsedLogEntry(id: index, source: source, timestamp: ts, level: .warning, category: "process_session", message: body, rawLine: line)
        }
        // Check self-recovering retry warnings before generic "failed:" / "失败" error substrings.
        if utf8Contains(body, "Retrying confirmed") || utf8Contains(body, "Retrying Gemini Web request") {
            let category = utf8Contains(body, "process_session") ? "process_session" : source.rawValue
            return ParsedLogEntry(id: index, source: source, timestamp: ts, level: .warning, category: category, message: body, rawLine: line)
        }
        if utf8Contains(body, "Chat retries exhausted") || utf8Contains(body, "[FAILED]") || utf8Contains(body, "ERROR") || utf8Contains(body, "failed:") || utf8Contains(body, "失败") {
            return ParsedLogEntry(id: index, source: source, timestamp: ts, level: .error, category: source.rawValue, message: body, rawLine: line)
        }
        if body.hasPrefix("WARNING:") || utf8Contains(body, "unavailable") || utf8Contains(body, "access denied") || utf8Contains(body, "handshake_retry") || utf8Contains(body, "poll_reconnect") {
            let category = utf8Contains(body, "Web Task") ? "web_task_approvals" : (utf8Contains(body, "process_session") ? "process_session" : source.rawValue)
            return ParsedLogEntry(id: index, source: source, timestamp: ts, level: .warning, category: category, message: body, rawLine: line)
        }
        if utf8Contains(body, "listening on http://") || body.hasPrefix("gemini-auto-approve v") {
            return ParsedLogEntry(id: index, source: source, timestamp: ts, level: .success, category: "lifecycle", message: body, rawLine: line)
        }

        return ParsedLogEntry(
            id: index,
            source: source,
            timestamp: ts,
            level: .info,
            category: source.rawValue,
            message: body,
            rawLine: line
        )
    }

    private func parseLoguruLine(
        _ trimmed: String,
        index: Int,
        source: LogSource,
        rawLine: String
    ) -> ParsedLogEntry? {
        guard let firstSep = utf8Index(of: " | ", in: trimmed, from: trimmed.startIndex) else { return nil }
        let afterFirst = trimmed.index(firstSep, offsetBy: 3)
        guard let secondSep = utf8Index(of: " | ", in: trimmed, from: afterFirst) else { return nil }
        let levelSlice = fastTrimSlice(trimmed[afterFirst..<secondSep])
        guard let level = mapKnownLevel(levelSlice) else { return nil }

        let ts = extractClockTime(from: trimmed[..<firstSep])
        let restStart = trimmed.index(secondSep, offsetBy: 3)
        let rest = trimmed[restStart...]
        let (cat, msg): (String, String) = {
            if let dash = utf8Index(of: " - ", in: trimmed, from: restStart) {
                let c = String(fastTrimSlice(trimmed[restStart..<dash]))
                let mStart = trimmed.index(dash, offsetBy: 3)
                let m = String(fastTrimSlice(trimmed[mStart...]))
                return (c, m)
            }
            return (source.displayName, String(rest))
        }()
        return ParsedLogEntry(
            id: index,
            source: source,
            timestamp: ts,
            level: level,
            category: cat,
            message: msg,
            rawLine: rawLine
        )
    }

    /// Parses Python stdlib logging lines: `YYYY-MM-DD HH:MM:SS[.,ms] LEVEL logger.name: message`.
    private func parseStdlibLoggingLine(
        _ trimmed: String,
        index: Int,
        source: LogSource,
        rawLine: String
    ) -> ParsedLogEntry? {
        let utf8 = trimmed.utf8
        guard utf8.count >= 24 else { return nil }
        let firstByte = utf8[utf8.startIndex]
        guard firstByte >= 48 && firstByte <= 57 else { return nil }

        guard let firstSpace = trimmed.firstIndex(where: \.isWhitespace) else { return nil }
        let datePart = trimmed[..<firstSpace]
        guard isDateYYYYMMDD(datePart) else { return nil }

        let afterDate = trimmed[firstSpace...].drop(while: \.isWhitespace)
        guard let secondSpace = afterDate.firstIndex(where: \.isWhitespace) else { return nil }
        let timePart = afterDate[..<secondSpace]
        guard isClockHHMMSS(timePart) else { return nil }

        let afterTime = afterDate[secondSpace...].drop(while: \.isWhitespace)
        guard let thirdSpace = afterTime.firstIndex(where: \.isWhitespace) else { return nil }
        guard let level = mapKnownLevel(afterTime[..<thirdSpace]) else { return nil }

        let restSlice = afterTime[thirdSpace...].drop(while: \.isWhitespace)
        guard !restSlice.isEmpty else { return nil }

        let ts = String(timePart.prefix(8))
        let (category, message): (String, String) = {
            if let colonIdx = utf8Index(of: ": ", in: trimmed, from: restSlice.startIndex) {
                let candidateCat = trimmed[restSlice.startIndex..<colonIdx]
                if !candidateCat.isEmpty && !candidateCat.contains(where: \.isWhitespace) {
                    let bodyStart = trimmed.index(colonIdx, offsetBy: 2)
                    let body = String(fastTrimSlice(trimmed[bodyStart...]))
                    return (String(candidateCat), body)
                }
            }
            return (source.rawValue, String(restSlice))
        }()

        return ParsedLogEntry(
            id: index,
            source: source,
            timestamp: ts,
            level: level,
            category: category,
            message: message,
            rawLine: rawLine
        )
    }

    /// Extracts an optional leading `[YYYY-MM-DD HH:MM:SS] ` bracket timestamp into `(HH:MM:SS, body)`.
    private func extractLeadingBracketTimestamp(from raw: String) -> (timestamp: String?, body: String) {
        guard raw.utf8.first == 91, // '['
              let closeIdx = raw.firstIndex(of: "]")
        else {
            return (nil, raw)
        }
        let inner = raw[raw.index(after: raw.startIndex)..<closeIdx]
        guard let spaceIdx = inner.firstIndex(of: " ") else { return (nil, raw) }
        let datePart = inner[..<spaceIdx]
        let timePart = inner[inner.index(after: spaceIdx)...].drop(while: { $0 == " " })
        guard !timePart.contains(" "), isDateYYYYMMDD(datePart), isClockHHMMSS(timePart) else {
            return (nil, raw)
        }
        let afterBracket = raw[raw.index(after: closeIdx)...]
        guard afterBracket.isEmpty || afterBracket.first?.isWhitespace == true else {
            return (nil, raw)
        }
        let clock = String(timePart.prefix(8))
        let body = String(fastTrimSlice(afterBracket))
        return (clock, body)
    }

    @inline(__always)
    private func utf8Contains(_ haystack: String, _ needle: StaticString) -> Bool {
        utf8Index(of: needle, in: haystack, from: haystack.startIndex) != nil
    }

    private func utf8Index(of needle: StaticString, in haystack: String, from start: String.Index) -> String.Index? {
        let h = haystack.utf8
        let nCount = needle.utf8CodeUnitCount
        guard nCount > 0 else { return start }
        let avail = h.distance(from: start, to: h.endIndex)
        guard avail >= nCount else { return nil }
        return needle.withUTF8Buffer { n in
            let first = n[0]
            let limit = avail - nCount
            var i = start
            for _ in 0...limit {
                if h[i] == first {
                    var hi = h.index(after: i)
                    var matched = true
                    for j in 1..<nCount {
                        if h[hi] != n[j] { matched = false; break }
                        hi = h.index(after: hi)
                    }
                    if matched { return i }
                }
                i = h.index(after: i)
            }
            return nil
        }
    }

    @inline(__always)
    private func fastTrimSlice(_ s: Substring) -> Substring {
        let utf8 = s.utf8
        var start = utf8.startIndex
        var end = utf8.endIndex
        while start < end {
            let b = utf8[start]
            if b == 32 || b == 9 || b == 10 || b == 13 { start = utf8.index(after: start) }
            else { break }
        }
        while end > start {
            let prev = utf8.index(before: end)
            let b = utf8[prev]
            if b == 32 || b == 9 || b == 10 || b == 13 { end = prev }
            else { break }
        }
        return s[start..<end]
    }

    private func fastTrimWhitespace(_ s: String) -> String {
        let utf8 = s.utf8
        guard let first = utf8.first, let last = utf8.last else { return s }
        if first > 32 && first < 127 && last > 32 && last < 127 { return s }
        return String(fastTrimSlice(s[...]))
    }

    private func isDateYYYYMMDD(_ s: Substring) -> Bool {
        let utf8 = s.utf8
        guard utf8.count == 10 else { return false }
        var idx = utf8.startIndex
        for pos in 0..<10 {
            let b = utf8[idx]
            if pos == 4 || pos == 7 {
                if b != 45 { return false }
            } else if b < 48 || b > 57 {
                return false
            }
            idx = utf8.index(after: idx)
        }
        return true
    }

    private func isClockHHMMSS(_ s: Substring) -> Bool {
        let utf8 = s.utf8
        let count = utf8.count
        guard count >= 8 else { return false }
        var idx = utf8.startIndex
        for pos in 0..<8 {
            let b = utf8[idx]
            if pos == 2 || pos == 5 {
                if b != 58 { return false }
            } else if b < 48 || b > 57 {
                return false
            }
            idx = utf8.index(after: idx)
        }
        if count > 8 {
            let sep = utf8[idx]
            guard (sep == 46 || sep == 44), count > 9 else { return false }
            idx = utf8.index(after: idx)
            while idx < utf8.endIndex {
                let b = utf8[idx]
                if b < 48 || b > 57 { return false }
                idx = utf8.index(after: idx)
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
        case "DEBUG", "TRACE": return .debug
        case "INFO": return .info
        case "SUCCESS": return .success
        case "WARNING", "WARN": return .warning
        case "ERROR", "CRITICAL": return .error
        default:
            switch token.uppercased() {
            case "DEBUG", "TRACE": return .debug
            case "INFO": return .info
            case "SUCCESS": return .success
            case "WARNING", "WARN": return .warning
            case "ERROR", "CRITICAL": return .error
            default: return nil
            }
        }
    }
}
