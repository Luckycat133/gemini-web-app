import Foundation

/// Comment-, quote-, multiline-, and subtable-aware TOML, JSONC, escaping, and atomic file helpers.
extension ClientConnectService {
    static func isLoopbackGatewayURL(_ rawURL: String) -> Bool {
        guard let host = URL(string: rawURL.trimmingCharacters(in: .whitespacesAndNewlines))?.host?.lowercased() else { return false }
        return ["127.0.0.1", "localhost", "::1", "[::1]"].contains(host)
    }

    static func escapeTOML(_ value: String) -> String {
        value.replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
            .replacingOccurrences(of: "\n", with: "\\n")
            .replacingOccurrences(of: "\r", with: "\\r")
            .replacingOccurrences(of: "\t", with: "\\t")
    }

    static func escapeJSON(_ value: String) -> String { escapeTOML(value) }

    static func shellQuote(_ value: String) -> String {
        value.range(of: #"^[A-Za-z0-9_./:@=-]+$"#, options: .regularExpression) != nil
            ? value
            : "'\(value.replacingOccurrences(of: "'", with: #"'\''"#))'"
    }

    // MARK: - JSONC & Atomic File Helpers

    static func stripJSONC(_ text: String) -> String {
        let chars = Array(text)
        var noComments: [Character] = []
        noComments.reserveCapacity(chars.count)
        var i = 0, inString = false, escaped = false
        while i < chars.count {
            let ch = chars[i]
            if inString {
                noComments.append(ch)
                if escaped { escaped = false } else if ch == "\\" { escaped = true } else if ch == "\"" { inString = false }
                i += 1
            } else if ch == "\"" {
                inString = true
                noComments.append(ch)
                i += 1
            } else if ch == "/" && i + 1 < chars.count && chars[i + 1] == "/" {
                i += 2
                while i < chars.count && !chars[i].isNewline { i += 1 }
            } else if ch == "/" && i + 1 < chars.count && chars[i + 1] == "*" {
                i += 2
                while i + 1 < chars.count && !(chars[i] == "*" && chars[i + 1] == "/") { i += 1 }
                i += 2
            } else {
                noComments.append(ch)
                i += 1
            }
        }
        var out: [Character] = []
        out.reserveCapacity(noComments.count)
        inString = false
        escaped = false
        for j in noComments.indices {
            let ch = noComments[j]
            if inString {
                out.append(ch)
                if escaped { escaped = false } else if ch == "\\" { escaped = true } else if ch == "\"" { inString = false }
            } else if ch == "\"" {
                inString = true
                out.append(ch)
            } else if ch == "," {
                var k = j + 1
                while k < noComments.count && noComments[k].isWhitespace { k += 1 }
                if k >= noComments.count || (noComments[k] != "}" && noComments[k] != "]") { out.append(ch) }
            } else {
                out.append(ch)
            }
        }
        return String(out)
    }

    func readJSONObject(from url: URL, allowJSONC: Bool) throws -> [String: Any] {
        let data: Data
        do { data = try Data(contentsOf: url) }
        catch { throw ClientConnectError.fileOperationFailed("Unable to read config file (\(url.path)): \(error.localizedDescription)") }
        guard let text = String(data: data, encoding: .utf8) else { throw ClientConnectError.invalidJSON(url.path) }
        if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return [:] }
        let cleaned = allowJSONC ? Self.stripJSONC(text) : text
        guard let cleanedData = cleaned.data(using: .utf8),
              let parsed = try? JSONSerialization.jsonObject(with: cleanedData) as? [String: Any] else {
            throw ClientConnectError.invalidJSON(url.path)
        }
        return parsed
    }

    func ensureParentDir(for url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    }

    func createBackupOnce(for url: URL) throws {
        let backup = url.appendingPathExtension("bak")
        guard !FileManager.default.fileExists(atPath: backup.path) else { return }
        try Data(contentsOf: url).write(to: backup, options: [.atomic])
    }

    func writeAtomically(_ text: String, to url: URL) throws {
        guard let data = text.data(using: .utf8) else {
            throw ClientConnectError.fileOperationFailed("Unable to encode UTF-8 config for \(url.path)")
        }
        try data.write(to: url, options: [.atomic])
    }

    func writeJSONAtomically(_ object: [String: Any], to url: URL) throws {
        try JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted, .sortedKeys]).write(to: url, options: [.atomic])
    }

    // MARK: - TOML Section & Key Helpers

    static func stripTOMLComment(_ line: String) -> String {
        var inDouble = false, inSingle = false, escaped = false, out = ""
        for ch in line {
            if escaped { out.append(ch); escaped = false; continue }
            if inDouble {
                out.append(ch)
                if ch == "\\" { escaped = true } else if ch == "\"" { inDouble = false }
            } else if inSingle {
                out.append(ch)
                if ch == "'" { inSingle = false }
            } else if ch == "#" {
                break
            } else {
                if ch == "\"" { inDouble = true } else if ch == "'" { inSingle = true }
                out.append(ch)
            }
        }
        return out
    }

    static func splitTOMLDottedHeader(_ inner: String) -> [String] {
        var parts: [String] = [], current = ""
        var inDouble = false, inSingle = false, escaped = false
        for ch in inner {
            if escaped { current.append(ch); escaped = false; continue }
            if inDouble {
                if ch == "\\" { escaped = true } else if ch == "\"" { inDouble = false } else { current.append(ch) }
            } else if inSingle {
                if ch == "'" { inSingle = false } else { current.append(ch) }
            } else if ch == "\"" {
                inDouble = true
            } else if ch == "'" {
                inSingle = true
            } else if ch == "." {
                parts.append(current.trimmingCharacters(in: .whitespaces))
                current = ""
            } else {
                current.append(ch)
            }
        }
        parts.append(current.trimmingCharacters(in: .whitespaces))
        return parts
    }

    static func matchesTOMLSectionHeader(_ line: String, table: String, key: String) -> Bool {
        let s = stripTOMLComment(line).trimmingCharacters(in: .whitespaces)
        guard s.hasPrefix("["), s.hasSuffix("]"), !s.hasPrefix("[[") else { return false }
        let parts = splitTOMLDottedHeader(String(s.dropFirst().dropLast()).trimmingCharacters(in: .whitespaces))
        return parts.count >= 2 && parts[0] == table && parts[1] == key
    }

    static func isAnyTOMLHeader(_ line: String) -> Bool {
        let s = stripTOMLComment(line).trimmingCharacters(in: .whitespaces)
        if s.hasPrefix("[[") && s.hasSuffix("]]") && s.count > 4 { return true }
        guard s.hasPrefix("["), s.hasSuffix("]"), s.count > 2 else { return false }
        var inDouble = false, inSingle = false, escaped = false
        for ch in s.dropFirst().dropLast() {
            if escaped { escaped = false; continue }
            if inDouble { if ch == "\\" { escaped = true } else if ch == "\"" { inDouble = false } }
            else if inSingle { if ch == "'" { inSingle = false } }
            else if ch == "\"" { inDouble = true }
            else if ch == "'" { inSingle = true }
            else if ch == "," || ch == "=" { return false }
        }
        return !inDouble && !inSingle
    }

    private struct TOMLLexState {
        var multilineDouble = false
        var multilineSingle = false
        var bracketDepth = 0
        var isInsideMultilineConstruct: Bool { multilineDouble || multilineSingle || bracketDepth > 0 }

        mutating func consume(line: String) {
            let chars = Array(line)
            var i = 0, inDouble = false, inSingle = false
            func isTriple(_ quote: Character) -> Bool {
                i + 2 < chars.count && chars[i] == quote && chars[i + 1] == quote && chars[i + 2] == quote
            }
            while i < chars.count {
                let ch = chars[i]
                if multilineDouble {
                    if ch == "\\" { i += 2 } else if isTriple("\"") { multilineDouble = false; i += 3 } else { i += 1 }
                } else if multilineSingle {
                    if isTriple("'") { multilineSingle = false; i += 3 } else { i += 1 }
                } else if inDouble {
                    if ch == "\\" { i += 2 } else { if ch == "\"" { inDouble = false }; i += 1 }
                } else if inSingle {
                    if ch == "'" { inSingle = false }
                    i += 1
                } else if ch == "#" {
                    break
                } else if isTriple("\"") {
                    multilineDouble = true
                    i += 3
                } else if isTriple("'") {
                    multilineSingle = true
                    i += 3
                } else {
                    if ch == "\"" { inDouble = true }
                    else if ch == "'" { inSingle = true }
                    else if ch == "[" { bracketDepth += 1 }
                    else if ch == "]" { bracketDepth = max(0, bracketDepth - 1) }
                    i += 1
                }
            }
        }
    }

    static func extractTOMLSectionBody(from text: String, table: String, key: String) -> String? {
        var inside = false, collected: [String] = [], lex = TOMLLexState()
        for line in text.components(separatedBy: .newlines) {
            if !lex.isInsideMultilineConstruct && isAnyTOMLHeader(line) {
                if inside { break }
                let s = stripTOMLComment(line).trimmingCharacters(in: .whitespaces)
                if !s.hasPrefix("[[") {
                    let parts = splitTOMLDottedHeader(String(s.dropFirst().dropLast()))
                    if parts.count == 2 && parts[0] == table && parts[1] == key {
                        inside = true
                        continue
                    }
                }
            } else if inside {
                collected.append(line)
            }
            lex.consume(line: line)
        }
        return inside ? collected.joined(separator: "\n") : nil
    }

    static func removeTOMLSection(from text: String, table: String, key: String) -> String {
        var result: [String] = [], skipping = false, lex = TOMLLexState()
        for line in text.components(separatedBy: .newlines) {
            if !lex.isInsideMultilineConstruct && isAnyTOMLHeader(line) {
                if matchesTOMLSectionHeader(line, table: table, key: key) {
                    skipping = true
                    if result.last?.trimmingCharacters(in: .whitespaces).isEmpty == true { result.removeLast() }
                    continue
                }
                skipping = false
            }
            if !skipping { result.append(line) }
            lex.consume(line: line)
        }
        return result.joined(separator: "\n")
    }

    static func parseTOMLKeyValues(from body: String) -> [String: String] {
        var out: [String: String] = [:]
        for line in body.components(separatedBy: .newlines) {
            let s = stripTOMLComment(line).trimmingCharacters(in: .whitespaces)
            guard !s.isEmpty, let eqIdx = s.firstIndex(of: "=") else { continue }
            let rawKey = s[..<eqIdx].trimmingCharacters(in: .whitespaces)
            let rawVal = s[s.index(after: eqIdx)...].trimmingCharacters(in: .whitespaces)
            guard !rawKey.isEmpty, !rawVal.isEmpty else { continue }
            if rawVal.hasPrefix("\"") && rawVal.hasSuffix("\"") && rawVal.count >= 2 {
                out[rawKey] = String(rawVal.dropFirst().dropLast())
                    .replacingOccurrences(of: #"\""#, with: "\"")
                    .replacingOccurrences(of: #"\\"#, with: "\\")
            } else if rawVal.hasPrefix("'") && rawVal.hasSuffix("'") && rawVal.count >= 2 {
                out[rawKey] = String(rawVal.dropFirst().dropLast())
            } else {
                out[rawKey] = rawVal
            }
        }
        return out
    }

    static func extractTopLevelTOMLBody(from text: String) -> String {
        text.split(whereSeparator: \.isNewline)
            .prefix { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("[") }
            .map(String.init)
            .joined(separator: "\n")
    }

    private static func matchesTOMLKeyLine(_ trimmed: String, key: String) -> Bool {
        [key, "\"\(key)\"", "'\(key)'"].contains {
            trimmed.hasPrefix($0) && trimmed.dropFirst($0.count).trimmingCharacters(in: .whitespaces).hasPrefix("=")
        }
    }

    private static func editTopLevelTOMLKey(in text: String, key: String, replacement: String?) -> String {
        let lines = text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).map(String.init)
        var out: [String] = [], inTable = false, replaced = false, firstTableIndex: Int?, lex = TOMLLexState()
        for line in lines {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            let inMultiline = lex.multilineDouble || lex.multilineSingle
            if !inMultiline && trimmed.hasPrefix("[") {
                inTable = true
                if firstTableIndex == nil { firstTableIndex = out.count }
                out.append(line)
                continue
            }
            if !inMultiline && !inTable && matchesTOMLKeyLine(trimmed, key: key) {
                if let replacement, !replaced {
                    out.append("\(key) = \(replacement)")
                    replaced = true
                }
                continue
            }
            lex.consume(line: line)
            out.append(line)
        }
        if let replacement, !replaced { out.insert("\(key) = \(replacement)", at: firstTableIndex ?? out.count) }
        return out.joined(separator: "\n")
    }

    static func setTopLevelTOMLKey(in text: String, key: String, value: String) -> String {
        editTopLevelTOMLKey(in: text, key: key, replacement: value)
    }

    static func removeTOMLKey(in text: String, key: String) -> String {
        editTopLevelTOMLKey(in: text, key: key, replacement: nil)
    }
}
