import Foundation

public struct LogTailer: Sendable {
    public let gatewayLogURL: URL
    public let approverLogURL: URL
    private let maxTailBytes: Int
    private let maxLineBytes: Int

    public init(
        gatewayLogURL: URL? = nil,
        approverLogURL: URL? = nil,
        maxTailBytes: Int = 262_144,
        maxLineBytes: Int = 65_536
    ) {
        let home = FileManager.default.homeDirectoryForCurrentUser
        self.gatewayLogURL = gatewayLogURL
            ?? home.appendingPathComponent(".local/state/crouter/logs/gemini-web-api.log")
        self.approverLogURL = approverLogURL
            ?? home.appendingPathComponent(".local/state/crouter/logs/gemini-auto-approver.log")
        self.maxTailBytes = max(4096, maxTailBytes)
        self.maxLineBytes = max(1024, maxLineBytes)
    }

    public func logURL(for source: LogSource) -> URL {
        switch source {
        case .gateway: return gatewayLogURL
        case .approver: return approverLogURL
        }
    }

    public func tail(source: LogSource, maxLines: Int = 250) -> [ParsedLogEntry] {
        let url = logURL(for: source)
        guard let handle = try? FileHandle(forReadingFrom: url) else {
            return []
        }
        defer { try? handle.close() }

        let fileSize = (try? handle.seekToEnd()) ?? 0
        if fileSize == 0 { return [] }
        let readOffset = fileSize > UInt64(maxTailBytes) ? (fileSize - UInt64(maxTailBytes)) : 0
        try? handle.seek(toOffset: readOffset)
        let data = (try? handle.readToEnd()) ?? Data()
        let boundedData = data.count > maxTailBytes ? Data(data.suffix(maxTailBytes)) : data
        let text = String(decoding: boundedData, as: UTF8.self)

        var lines = text.split(whereSeparator: \.isNewline).map(String.init)
        if readOffset > 0 && !lines.isEmpty {
            lines.removeFirst() // drop partial leading line
        }
        if lines.count > maxLines {
            lines = Array(lines.suffix(maxLines))
        }

        let maxLineScalars = maxLineBytes * 2
        return lines.enumerated().map { idx, raw in
            let bounded: String
            if raw.count > maxLineScalars || raw.utf8.count > maxLineBytes {
                var truncated = String.UnicodeScalarView()
                var usedBytes = 0
                for scalar in raw.unicodeScalars {
                    let scalarBytes = scalar.utf8.count
                    if usedBytes + scalarBytes > maxLineBytes {
                        break
                    }
                    truncated.append(scalar)
                    usedBytes += scalarBytes
                }
                bounded = String(truncated) + "…"
            } else {
                bounded = raw
            }
            return parse(line: bounded, index: idx, source: source)
        }
    }

    public func parse(line: String, index: Int, source: LogSource) -> ParsedLogEntry {
        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)

        // Loguru format: "2026-12-15 23:22:47.391 | SUCCESS  | gemini_webapi.client:init:346 - Message"
        let parts = trimmed.components(separatedBy: " | ")
        if parts.count >= 3 {
            let lvlToken = parts[1].trimmingCharacters(in: .whitespaces).uppercased()
            if let level = mapKnownLevel(lvlToken) {
                let ts = extractClockTime(from: parts[0])
                let rest = parts.dropFirst(2).joined(separator: " | ")
                let (cat, msg): (String, String) = {
                    if let sep = rest.range(of: " - ") {
                        let c = String(rest[..<sep.lowerBound]).trimmingCharacters(in: .whitespaces)
                        let m = String(rest[sep.upperBound...]).trimmingCharacters(in: .whitespaces)
                        return (c, m)
                    }
                    return (source.displayName, rest)
                }()
                return ParsedLogEntry(
                    id: index,
                    source: source,
                    timestamp: ts,
                    level: level,
                    category: cat,
                    message: msg,
                    rawLine: line
                )
            }
        }

        // Python stdlib logging format: "2027-01-01 20:58:56 WARNING gemini_web_gateway.stream_telemetry: message"
        if let stdlibEntry = parseStdlibLoggingLine(trimmed, index: index, source: source, rawLine: line) {
            return stdlibEntry
        }

        // Approver & Gateway plain lines (check errors before warnings)
        let (ts, body) = extractLeadingBracketTimestamp(from: trimmed)

        if body.contains("[APPROVED]") {
            return ParsedLogEntry(id: index, source: source, timestamp: ts, level: .success, category: "approver", message: body, rawLine: line)
        }
        if body.contains("[UNVERIFIED]") || body.contains("tree_truncated")
            || body.contains("Refusing auto-approval") || body.contains("model_downgraded_to_helium")
            || body.contains("AUTO-HEAL") {
            return ParsedLogEntry(id: index, source: source, timestamp: ts, level: .warning, category: "approver", message: body, rawLine: line)
        }
        if body.contains("Suppressed post-emission") {
            return ParsedLogEntry(id: index, source: source, timestamp: ts, level: .warning, category: "gateway", message: body, rawLine: line)
        }
        if body.contains("gateway_request_error") {
            return ParsedLogEntry(id: index, source: source, timestamp: ts, level: .error, category: "gateway", message: body, rawLine: line)
        }
        if body.contains("tool_amnesia") || body.contains("tool-amnesia") {
            return ParsedLogEntry(id: index, source: source, timestamp: ts, level: .warning, category: "tool_amnesia", message: body, rawLine: line)
        }
        if body.contains("Retrying canned refusal") || body.contains("canned_refusal") || body.contains("Retrying refusal") {
            return ParsedLogEntry(id: index, source: source, timestamp: ts, level: .warning, category: "canned_refusal", message: body, rawLine: line)
        }
        if body.contains("gateway_slow_request") {
            return ParsedLogEntry(id: index, source: source, timestamp: ts, level: .warning, category: "slow_request", message: body, rawLine: line)
        }
        if body.contains("gateway_request_cancelled") {
            return ParsedLogEntry(id: index, source: source, timestamp: ts, level: .warning, category: "cancelled", message: body, rawLine: line)
        }
        if body.contains("processSession continuation rejected") {
            return ParsedLogEntry(id: index, source: source, timestamp: ts, level: .warning, category: "process_session", message: body, rawLine: line)
        }
        // Check self-recovering retry warnings before generic "failed:" / "失败" error substrings.
        if body.contains("Retrying confirmed") || body.contains("Retrying Gemini Web request") {
            let category = body.contains("process_session") ? "process_session" : source.rawValue
            return ParsedLogEntry(id: index, source: source, timestamp: ts, level: .warning, category: category, message: body, rawLine: line)
        }
        if body.contains("Chat retries exhausted") || body.contains("[FAILED]") || body.contains("ERROR") || body.contains("failed:") || body.contains("失败") {
            return ParsedLogEntry(id: index, source: source, timestamp: ts, level: .error, category: source.rawValue, message: body, rawLine: line)
        }
        if body.hasPrefix("WARNING:") || body.contains("unavailable") || body.contains("access denied") || body.contains("handshake_retry") || body.contains("poll_reconnect") {
            let category = body.contains("Web Task") ? "web_task_approvals" : (body.contains("process_session") ? "process_session" : source.rawValue)
            return ParsedLogEntry(id: index, source: source, timestamp: ts, level: .warning, category: category, message: body, rawLine: line)
        }
        if body.contains("listening on http://") || body.hasPrefix("gemini-auto-approve v") {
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

    /// Parses Python stdlib logging lines: `YYYY-MM-DD HH:MM:SS[.,ms] LEVEL logger.name: message`.
    private func parseStdlibLoggingLine(
        _ trimmed: String,
        index: Int,
        source: LogSource,
        rawLine: String
    ) -> ParsedLogEntry? {
        guard let firstSpace = trimmed.firstIndex(where: \.isWhitespace) else { return nil }
        let datePart = trimmed[..<firstSpace]
        guard isDateYYYYMMDD(datePart) else { return nil }

        let afterDate = trimmed[firstSpace...].drop(while: \.isWhitespace)
        guard let secondSpace = afterDate.firstIndex(where: \.isWhitespace) else { return nil }
        let timePart = afterDate[..<secondSpace]
        guard isClockHHMMSS(timePart) else { return nil }

        let afterTime = afterDate[secondSpace...].drop(while: \.isWhitespace)
        guard let thirdSpace = afterTime.firstIndex(where: \.isWhitespace) else { return nil }
        let levelToken = String(afterTime[..<thirdSpace]).uppercased()
        guard let level = mapKnownLevel(levelToken) else { return nil }

        let rest = String(afterTime[thirdSpace...].drop(while: \.isWhitespace))
        guard !rest.isEmpty else { return nil }

        let ts = String(timePart.prefix(8))
        let (category, message): (String, String) = {
            if let colonRange = rest.range(of: ": ") {
                let candidateCat = rest[..<colonRange.lowerBound]
                if !candidateCat.isEmpty && !candidateCat.contains(where: \.isWhitespace) {
                    let body = String(rest[colonRange.upperBound...]).trimmingCharacters(in: .whitespaces)
                    return (String(candidateCat), body)
                }
            }
            return (source.rawValue, rest)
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
        guard raw.hasPrefix("["),
              let closeIdx = raw.firstIndex(of: "]")
        else {
            return (nil, raw)
        }
        let inner = raw[raw.index(after: raw.startIndex)..<closeIdx]
        let tokens = inner.split(separator: " ", omittingEmptySubsequences: true)
        guard tokens.count == 2 else {
            return (nil, raw)
        }
        let datePart = tokens[0]
        let timePart = tokens[1]
        guard isDateYYYYMMDD(datePart), isClockHHMMSS(timePart) else {
            return (nil, raw)
        }
        let afterBracket = raw[raw.index(after: closeIdx)...]
        guard afterBracket.isEmpty || afterBracket.first?.isWhitespace == true else {
            return (nil, raw)
        }
        let clock = String(timePart.prefix(8))
        let body = String(afterBracket).trimmingCharacters(in: .whitespaces)
        return (clock, body)
    }

    private func isDateYYYYMMDD(_ s: Substring) -> Bool {
        let bytes = Array(s.utf8)
        guard bytes.count == 10, bytes[4] == UInt8(ascii: "-"), bytes[7] == UInt8(ascii: "-") else {
            return false
        }
        for i in [0, 1, 2, 3, 5, 6, 8, 9] {
            if bytes[i] < UInt8(ascii: "0") || bytes[i] > UInt8(ascii: "9") {
                return false
            }
        }
        return true
    }

    private func isClockHHMMSS(_ s: Substring) -> Bool {
        let bytes = Array(s.utf8)
        guard bytes.count >= 8, bytes[2] == UInt8(ascii: ":"), bytes[5] == UInt8(ascii: ":") else {
            return false
        }
        for i in [0, 1, 3, 4, 6, 7] {
            if bytes[i] < UInt8(ascii: "0") || bytes[i] > UInt8(ascii: "9") {
                return false
            }
        }
        if bytes.count > 8 {
            guard bytes[8] == UInt8(ascii: ".") || bytes[8] == UInt8(ascii: ","),
                  bytes.count > 9
            else {
                return false
            }
            for i in 9..<bytes.count {
                if bytes[i] < UInt8(ascii: "0") || bytes[i] > UInt8(ascii: "9") {
                    return false
                }
            }
        }
        return true
    }

    private func extractClockTime(from raw: String) -> String {
        let tokens = raw.trimmingCharacters(in: .whitespaces).split(separator: " ")
        if tokens.count >= 2 {
            let t = String(tokens[1])
            return String(t.prefix(8))
        }
        return String(raw.prefix(8))
    }

    private func mapKnownLevel(_ token: String) -> LogLevel? {
        switch token {
        case "DEBUG", "TRACE": return .debug
        case "INFO": return .info
        case "SUCCESS": return .success
        case "WARNING", "WARN": return .warning
        case "ERROR", "CRITICAL": return .error
        default: return nil
        }
    }
}
