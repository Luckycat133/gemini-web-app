import Foundation

/// Comment-, quote-, multiline-, and subtable-aware TOML section helpers for `ClientConnectService`.
extension ClientConnectService {
    static func stripTOMLComment(_ line: String) -> String {
        var inDouble = false
        var inSingle = false
        var escaped = false
        var out = ""
        for ch in line {
            if escaped {
                out.append(ch)
                escaped = false
                continue
            }
            if inDouble {
                out.append(ch)
                if ch == "\\" {
                    escaped = true
                } else if ch == "\"" {
                    inDouble = false
                }
                continue
            }
            if inSingle {
                out.append(ch)
                if ch == "'" {
                    inSingle = false
                }
                continue
            }
            if ch == "#" {
                break
            }
            if ch == "\"" {
                inDouble = true
            } else if ch == "'" {
                inSingle = true
            }
            out.append(ch)
        }
        return out
    }

    static func splitTOMLDottedHeader(_ inner: String) -> [String] {
        var parts: [String] = []
        var current = ""
        var inDouble = false
        var inSingle = false
        var escaped = false
        for ch in inner {
            if escaped {
                current.append(ch)
                escaped = false
                continue
            }
            if inDouble {
                if ch == "\\" {
                    escaped = true
                } else if ch == "\"" {
                    inDouble = false
                } else {
                    current.append(ch)
                }
                continue
            }
            if inSingle {
                if ch == "'" {
                    inSingle = false
                } else {
                    current.append(ch)
                }
                continue
            }
            if ch == "\"" {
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
        let stripped = stripTOMLComment(line).trimmingCharacters(in: .whitespaces)
        guard stripped.hasPrefix("["), stripped.hasSuffix("]"), !stripped.hasPrefix("[[") else {
            return false
        }
        let inner = String(stripped.dropFirst().dropLast()).trimmingCharacters(in: .whitespaces)
        let parts = splitTOMLDottedHeader(inner)
        return parts.count >= 2 && parts[0] == table && parts[1] == key
    }

    static func isAnyTOMLHeader(_ line: String) -> Bool {
        let stripped = stripTOMLComment(line).trimmingCharacters(in: .whitespaces)
        if stripped.hasPrefix("[[") && stripped.hasSuffix("]]") && stripped.count > 4 {
            return true
        }
        guard stripped.hasPrefix("["), stripped.hasSuffix("]"), stripped.count > 2 else {
            return false
        }
        // Reject array literals like `["a", "b"]` by checking no unquoted comma/equals exists.
        let inner = String(stripped.dropFirst().dropLast())
        var inDouble = false
        var inSingle = false
        var escaped = false
        for ch in inner {
            if escaped { escaped = false; continue }
            if inDouble {
                if ch == "\\" { escaped = true }
                else if ch == "\"" { inDouble = false }
            } else if inSingle {
                if ch == "'" { inSingle = false }
            } else if ch == "\"" {
                inDouble = true
            } else if ch == "'" {
                inSingle = true
            } else if ch == "," || ch == "=" {
                return false
            }
        }
        return !inDouble && !inSingle
    }

    private struct TOMLLexState {
        var multilineDouble = false
        var multilineSingle = false
        var bracketDepth = 0

        var isInsideMultilineConstruct: Bool {
            multilineDouble || multilineSingle || bracketDepth > 0
        }

        mutating func consume(line: String) {
            let chars = Array(line)
            var i = 0
            var inDouble = false
            var inSingle = false
            while i < chars.count {
                if multilineDouble {
                    if chars[i] == "\\" {
                        i += 2
                        continue
                    }
                    if i + 2 < chars.count && chars[i] == "\"" && chars[i + 1] == "\"" && chars[i + 2] == "\"" {
                        multilineDouble = false
                        i += 3
                        continue
                    }
                    i += 1
                    continue
                }
                if multilineSingle {
                    if i + 2 < chars.count && chars[i] == "'" && chars[i + 1] == "'" && chars[i + 2] == "'" {
                        multilineSingle = false
                        i += 3
                        continue
                    }
                    i += 1
                    continue
                }
                if inDouble {
                    if chars[i] == "\\" {
                        i += 2
                        continue
                    }
                    if chars[i] == "\"" {
                        inDouble = false
                    }
                    i += 1
                    continue
                }
                if inSingle {
                    if chars[i] == "'" {
                        inSingle = false
                    }
                    i += 1
                    continue
                }
                let ch = chars[i]
                if ch == "#" {
                    break
                }
                if i + 2 < chars.count && ch == "\"" && chars[i + 1] == "\"" && chars[i + 2] == "\"" {
                    multilineDouble = true
                    i += 3
                    continue
                }
                if i + 2 < chars.count && ch == "'" && chars[i + 1] == "'" && chars[i + 2] == "'" {
                    multilineSingle = true
                    i += 3
                    continue
                }
                if ch == "\"" {
                    inDouble = true
                } else if ch == "'" {
                    inSingle = true
                } else if ch == "[" {
                    bracketDepth += 1
                } else if ch == "]" {
                    bracketDepth = max(0, bracketDepth - 1)
                }
                i += 1
            }
        }
    }

    static func extractTOMLSectionBody(from text: String, table: String, key: String) -> String? {
        let lines = text.components(separatedBy: .newlines)
        var inside = false
        var collected: [String] = []
        var lex = TOMLLexState()

        for line in lines {
            let atTopLevel = !lex.isInsideMultilineConstruct
            if atTopLevel && isAnyTOMLHeader(line) {
                let stripped = stripTOMLComment(line).trimmingCharacters(in: .whitespaces)
                let inner = stripped.hasPrefix("[[") ? "" : String(stripped.dropFirst().dropLast())
                let parts = splitTOMLDottedHeader(inner)
                let isExactTarget = !stripped.hasPrefix("[[") && parts.count == 2 && parts[0] == table && parts[1] == key
                if inside {
                    break
                }
                if isExactTarget {
                    inside = true
                    continue
                }
            } else if inside {
                collected.append(line)
            }
            lex.consume(line: line)
        }
        return inside ? collected.joined(separator: "\n") : nil
    }

    static func removeTOMLSection(from text: String, table: String, key: String) -> String {
        let lines = text.components(separatedBy: .newlines)
        var result: [String] = []
        var skipping = false
        var lex = TOMLLexState()

        for line in lines {
            let atTopLevel = !lex.isInsideMultilineConstruct
            if atTopLevel && isAnyTOMLHeader(line) {
                if matchesTOMLSectionHeader(line, table: table, key: key) {
                    skipping = true
                    if let last = result.last, last.trimmingCharacters(in: .whitespaces).isEmpty {
                        result.removeLast()
                    }
                    continue
                } else {
                    skipping = false
                }
            }
            if !skipping {
                result.append(line)
            }
            lex.consume(line: line)
        }
        return result.joined(separator: "\n")
    }

    static func parseTOMLKeyValues(from body: String) -> [String: String] {
        var out: [String: String] = [:]
        for line in body.components(separatedBy: .newlines) {
            let stripped = stripTOMLComment(line).trimmingCharacters(in: .whitespaces)
            guard !stripped.isEmpty, let eqIdx = stripped.firstIndex(of: "=") else { continue }
            let rawKey = stripped[..<eqIdx].trimmingCharacters(in: .whitespaces)
            let rawVal = stripped[stripped.index(after: eqIdx)...].trimmingCharacters(in: .whitespaces)
            guard !rawKey.isEmpty, !rawVal.isEmpty else { continue }
            if rawVal.hasPrefix("\"") && rawVal.hasSuffix("\"") && rawVal.count >= 2 {
                let inner = String(rawVal.dropFirst().dropLast())
                    .replacingOccurrences(of: #"\""#, with: "\"")
                    .replacingOccurrences(of: #"\\"#, with: "\\")
                out[rawKey] = inner
            } else if rawVal.hasPrefix("'") && rawVal.hasSuffix("'") && rawVal.count >= 2 {
                out[rawKey] = String(rawVal.dropFirst().dropLast())
            } else {
                out[rawKey] = rawVal
            }
        }
        return out
    }
}
