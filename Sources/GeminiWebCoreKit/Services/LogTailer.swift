import Foundation

public struct LogTailer: Sendable {
    public let gatewayLogURL: URL
    public let approverLogURL: URL
    private let maxTailBytes: Int

    public init(
        gatewayLogURL: URL? = nil,
        approverLogURL: URL? = nil,
        maxTailBytes: Int = 262_144
    ) {
        let home = FileManager.default.homeDirectoryForCurrentUser
        self.gatewayLogURL = gatewayLogURL
            ?? home.appendingPathComponent(".local/state/crouter/logs/gemini-web-api.log")
        self.approverLogURL = approverLogURL
            ?? home.appendingPathComponent(".local/state/crouter/logs/gemini-auto-approver.log")
        self.maxTailBytes = max(4096, maxTailBytes)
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
        let text = String(decoding: data, as: UTF8.self)

        var lines = text.split(whereSeparator: \.isNewline).map(String.init)
        if readOffset > 0 && !lines.isEmpty {
            lines.removeFirst() // drop partial leading line
        }
        if lines.count > maxLines {
            lines = Array(lines.suffix(maxLines))
        }

        return lines.enumerated().map { idx, raw in
            parse(line: raw, index: idx, source: source)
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

        // Approver & Gateway plain lines (check errors before warnings)
        if trimmed.contains("[APPROVED]") {
            return ParsedLogEntry(id: index, source: source, timestamp: nil, level: .success, category: "approver", message: trimmed, rawLine: line)
        }
        if trimmed.contains("[UNVERIFIED]") {
            return ParsedLogEntry(id: index, source: source, timestamp: nil, level: .warning, category: "approver", message: trimmed, rawLine: line)
        }
        if trimmed.contains("Chat retries exhausted") || trimmed.contains("[FAILED]") || trimmed.contains("ERROR") || trimmed.contains("failed:") || trimmed.contains("失败") {
            return ParsedLogEntry(id: index, source: source, timestamp: nil, level: .error, category: source.rawValue, message: trimmed, rawLine: line)
        }
        if trimmed.hasPrefix("WARNING:") || trimmed.contains("Retrying confirmed") || trimmed.contains("unavailable") || trimmed.contains("access denied") || trimmed.contains("handshake_retry") || trimmed.contains("poll_reconnect") {
            let category = trimmed.contains("Web Task") ? "web_task_approvals" : (trimmed.contains("process_session") ? "process_session" : source.rawValue)
            return ParsedLogEntry(id: index, source: source, timestamp: nil, level: .warning, category: category, message: trimmed, rawLine: line)
        }
        if trimmed.contains("listening on http://") || trimmed.hasPrefix("gemini-auto-approve v") {
            return ParsedLogEntry(id: index, source: source, timestamp: nil, level: .success, category: "lifecycle", message: trimmed, rawLine: line)
        }

        return ParsedLogEntry(
            id: index,
            source: source,
            timestamp: nil,
            level: .info,
            category: source.rawValue,
            message: trimmed,
            rawLine: line
        )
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
