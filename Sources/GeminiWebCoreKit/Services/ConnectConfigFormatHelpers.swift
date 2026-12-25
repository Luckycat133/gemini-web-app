import Foundation

/// Escaping, loopback URL checks, and JSON/JSONC file helpers for `ClientConnectService`.
extension ClientConnectService {
    static func isLoopbackGatewayURL(_ rawURL: String) -> Bool {
        let trimmed = rawURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed), let host = url.host?.lowercased() else {
            return false
        }
        return host == "127.0.0.1" || host == "localhost" || host == "::1" || host == "[::1]"
    }

    static func escapeTOML(_ value: String) -> String {
        value
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
            .replacingOccurrences(of: "\n", with: "\\n")
            .replacingOccurrences(of: "\r", with: "\\r")
            .replacingOccurrences(of: "\t", with: "\\t")
    }

    static func escapeJSON(_ value: String) -> String {
        escapeTOML(value)
    }

    static func shellQuote(_ value: String) -> String {
        if value.range(of: #"^[A-Za-z0-9_./:@=-]+$"#, options: .regularExpression) != nil {
            return value
        }
        return "'\(value.replacingOccurrences(of: "'", with: #"'\''"#))'"
    }

    static func stripJSONC(_ text: String) -> String {
        let chars = Array(text)
        var noComments: [Character] = []
        var i = 0
        var inString = false
        var escaped = false

        while i < chars.count {
            let ch = chars[i]
            if inString {
                noComments.append(ch)
                if escaped {
                    escaped = false
                } else if ch == "\\" {
                    escaped = true
                } else if ch == "\"" {
                    inString = false
                }
                i += 1
                continue
            }
            if ch == "\"" {
                inString = true
                noComments.append(ch)
                i += 1
                continue
            }
            if ch == "/" && i + 1 < chars.count && chars[i + 1] == "/" {
                i += 2
                // Use `.isNewline` so Swift CRLF (`"\r\n"` single grapheme cluster) terminates comments cleanly.
                while i < chars.count && !chars[i].isNewline {
                    i += 1
                }
                continue
            }
            if ch == "/" && i + 1 < chars.count && chars[i + 1] == "*" {
                i += 2
                while i + 1 < chars.count && !(chars[i] == "*" && chars[i + 1] == "/") {
                    i += 1
                }
                i += 2
                continue
            }
            noComments.append(ch)
            i += 1
        }

        // Remove trailing commas before `}` or `]` outside strings.
        var out: [Character] = []
        inString = false
        escaped = false
        var j = 0
        while j < noComments.count {
            let ch = noComments[j]
            if inString {
                out.append(ch)
                if escaped {
                    escaped = false
                } else if ch == "\\" {
                    escaped = true
                } else if ch == "\"" {
                    inString = false
                }
                j += 1
                continue
            }
            if ch == "\"" {
                inString = true
                out.append(ch)
                j += 1
                continue
            }
            if ch == "," {
                var k = j + 1
                while k < noComments.count && noComments[k].isWhitespace {
                    k += 1
                }
                if k < noComments.count && (noComments[k] == "}" || noComments[k] == "]") {
                    j += 1
                    continue
                }
            }
            out.append(ch)
            j += 1
        }
        return String(out)
    }

    func readJSONObject(from url: URL, allowJSONC: Bool) throws -> [String: Any] {
        let data: Data
        do {
            data = try Data(contentsOf: url)
        } catch {
            throw ClientConnectError.fileOperationFailed(
                "Unable to read config file (\(url.path)): \(error.localizedDescription)"
            )
        }
        guard let text = String(data: data, encoding: .utf8) else {
            throw ClientConnectError.invalidJSON(url.path)
        }
        if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return [:]
        }
        let cleaned = allowJSONC ? Self.stripJSONC(text) : text
        guard let cleanedData = cleaned.data(using: .utf8) else {
            throw ClientConnectError.invalidJSON(url.path)
        }
        do {
            guard let parsed = try JSONSerialization.jsonObject(with: cleanedData) as? [String: Any] else {
                throw ClientConnectError.invalidJSON(url.path)
            }
            return parsed
        } catch let err as ClientConnectError {
            throw err
        } catch {
            throw ClientConnectError.invalidJSON(url.path)
        }
    }

    func ensureParentDir(for url: URL) throws {
        let dir = url.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }

    func createBackupOnce(for url: URL) throws {
        let backup = url.appendingPathExtension("bak")
        guard !FileManager.default.fileExists(atPath: backup.path) else { return }
        let data = try Data(contentsOf: url)
        try data.write(to: backup, options: [.atomic])
    }

    func writeAtomically(_ text: String, to url: URL) throws {
        guard let data = text.data(using: .utf8) else {
            throw ClientConnectError.fileOperationFailed("Unable to encode UTF-8 config for \(url.path)")
        }
        try data.write(to: url, options: [.atomic])
    }

    func writeJSONAtomically(_ object: [String: Any], to url: URL) throws {
        let data = try JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted, .sortedKeys])
        try data.write(to: url, options: [.atomic])
    }
}
