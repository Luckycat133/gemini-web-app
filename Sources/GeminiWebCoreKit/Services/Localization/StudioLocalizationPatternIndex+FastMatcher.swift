import Foundation

extension LanguagePatternIndex {
    /// Compiled pure-Swift UTF-8 matcher for `^L_0 C_1 L_1 ... C_k L_k$` where every non-final capture
    /// is unambiguous (`.digits`, `.digitsSlash`, `.notCloseParen`, `.identChars`), or `k == 1`.
    struct FastMatcher {
        let literals: [[UInt8]] // count == captures.count + 1
        let captures: [CaptureKind]
        let templateParts: [TemplatePart]

        func matchAndRender(_ english: String) -> String? {
            let utf8 = english.utf8
            let total = utf8.count
            let prefix = literals[0]
            let suffix = literals[captures.count]
            guard total >= prefix.count + suffix.count else { return nil }

            var cursor = utf8.startIndex
            for b in prefix {
                if utf8[cursor] != b { return nil }
                cursor = utf8.index(after: cursor)
            }
            var endLimit = utf8.endIndex
            if !suffix.isEmpty {
                var sIdx = endLimit
                for b in suffix.reversed() {
                    sIdx = utf8.index(before: sIdx)
                    if utf8[sIdx] != b { return nil }
                }
                endLimit = sIdx
            }

            var slices: [(String.Index, String.Index)] = []
            slices.reserveCapacity(captures.count)

            for i in 0..<captures.count {
                let kind = captures[i]
                let isLast = (i == captures.count - 1)
                let capStart = cursor
                let capEnd: String.Index

                if isLast {
                    capEnd = endLimit
                    guard Self.validateSlice(utf8, from: capStart, to: capEnd, kind: kind) else { return nil }
                    cursor = capEnd
                } else {
                    guard let afterCap = Self.scanGreedyUnambiguous(utf8, from: capStart, limit: endLimit, kind: kind) else {
                        return nil
                    }
                    capEnd = afterCap
                    let sep = literals[i + 1]
                    var sepCur = capEnd
                    for b in sep {
                        guard sepCur < endLimit, utf8[sepCur] == b else { return nil }
                        sepCur = utf8.index(after: sepCur)
                    }
                    cursor = sepCur
                }
                slices.append((capStart, capEnd))
            }
            guard cursor == endLimit else { return nil }

            var out = ""
            out.reserveCapacity(total + 16)
            for part in templateParts {
                switch part {
                case .literal(let s): out.append(s)
                case .capture(let idx):
                    if idx < slices.count {
                        let (s, e) = slices[idx]
                        out.append(contentsOf: english[s..<e])
                    }
                }
            }
            return out
        }

        static func compile(source: String, template: String) -> FastMatcher? {
            guard source.hasPrefix("^"), source.hasSuffix("$") else { return nil }
            let body = source[source.index(after: source.startIndex)..<source.index(before: source.endIndex)]
            var literals: [[UInt8]] = []
            var captures: [CaptureKind] = []
            var curLit = ""
            var i = body.startIndex

            while i < body.endIndex {
                let ch = body[i]
                if ch == "\\" {
                    let next = body.index(after: i)
                    guard next < body.endIndex else { return nil }
                    let esc = body[next]
                    guard #"().[]+?*$^|\"#.contains(esc) else { return nil }
                    curLit.append(esc)
                    i = body.index(after: next)
                    continue
                }
                if ch == "(" {
                    let rem = body[i...]
                    let matched: (CaptureKind, Int)?
                    if rem.hasPrefix(#"(\d+/\d+)"#) { matched = (.digitsSlash, 9) }
                    else if rem.hasPrefix(#"(\d+)"#) { matched = (.digits, 5) }
                    else if rem.hasPrefix(#"(.+)"#) { matched = (.anyNonEmpty, 4) }
                    else if rem.hasPrefix(#"(.*)"#) { matched = (.anyOptional, 4) }
                    else if rem.hasPrefix(#"([^)]+)"#) { matched = (.notCloseParen, 7) }
                    else if rem.hasPrefix(#"([a-zA-Z0-9._-]+)"#) { matched = (.identChars, 17) }
                    else { matched = nil }
                    guard let (kind, len) = matched else { return nil }
                    literals.append(Array(curLit.utf8))
                    curLit = ""
                    captures.append(kind)
                    i = body.index(i, offsetBy: len)
                    continue
                }
                if ".[]+?*$^|)".contains(ch) { return nil }
                curLit.append(ch)
                i = body.index(after: i)
            }
            literals.append(Array(curLit.utf8))
            guard !captures.isEmpty else { return nil }
            if captures.count > 1 {
                for k in 0..<(captures.count - 1) {
                    switch captures[k] {
                    case .anyNonEmpty, .anyOptional: return nil
                    case .digits, .digitsSlash, .notCloseParen, .identChars: break
                    }
                }
            }
            guard let parts = parseTemplate(template) else { return nil }
            return FastMatcher(literals: literals, captures: captures, templateParts: parts)
        }

        private static func parseTemplate(_ template: String) -> [TemplatePart]? {
            var parts: [TemplatePart] = []
            var cur = ""
            var i = template.startIndex
            while i < template.endIndex {
                let ch = template[i]
                if ch == "\\" {
                    let next = template.index(after: i)
                    guard next < template.endIndex else { return nil }
                    cur.append(template[next])
                    i = template.index(after: next)
                    continue
                }
                if ch == "$" {
                    let next = template.index(after: i)
                    guard next < template.endIndex, let digit = template[next].wholeNumberValue, digit >= 1 else {
                        return nil
                    }
                    if !cur.isEmpty { parts.append(.literal(cur)); cur = "" }
                    parts.append(.capture(digit - 1))
                    i = template.index(after: next)
                    continue
                }
                cur.append(ch)
                i = template.index(after: i)
            }
            if !cur.isEmpty { parts.append(.literal(cur)) }
            return parts
        }

        private static func validateSlice(
            _ utf8: String.UTF8View,
            from start: String.Index,
            to end: String.Index,
            kind: CaptureKind
        ) -> Bool {
            switch kind {
            case .anyOptional:
                var i = start
                while i < end {
                    let b = utf8[i]
                    if b == 10 || b == 13 { return false }
                    i = utf8.index(after: i)
                }
                return true
            case .anyNonEmpty:
                guard start < end else { return false }
                var i = start
                while i < end {
                    let b = utf8[i]
                    if b == 10 || b == 13 { return false }
                    i = utf8.index(after: i)
                }
                return true
            case .digits:
                guard start < end else { return false }
                var i = start
                while i < end {
                    let b = utf8[i]
                    if b < 48 || b > 57 { return false }
                    i = utf8.index(after: i)
                }
                return true
            case .notCloseParen:
                guard start < end else { return false }
                var i = start
                while i < end {
                    let b = utf8[i]
                    if b == 41 || b == 10 || b == 13 { return false }
                    i = utf8.index(after: i)
                }
                return true
            case .digitsSlash:
                var i = start
                var d1 = 0
                while i < end, utf8[i] >= 48 && utf8[i] <= 57 { d1 += 1; i = utf8.index(after: i) }
                guard d1 > 0, i < end, utf8[i] == 47 else { return false }
                i = utf8.index(after: i)
                var d2 = 0
                while i < end, utf8[i] >= 48 && utf8[i] <= 57 { d2 += 1; i = utf8.index(after: i) }
                return d2 > 0 && i == end
            case .identChars:
                guard start < end else { return false }
                var i = start
                while i < end {
                    guard isIdentByte(utf8[i]) else { return false }
                    i = utf8.index(after: i)
                }
                return true
            }
        }

        private static func scanGreedyUnambiguous(
            _ utf8: String.UTF8View,
            from start: String.Index,
            limit: String.Index,
            kind: CaptureKind
        ) -> String.Index? {
            var i = start
            switch kind {
            case .digits:
                while i < limit, utf8[i] >= 48 && utf8[i] <= 57 { i = utf8.index(after: i) }
                return i > start ? i : nil
            case .digitsSlash:
                let s0 = i
                while i < limit, utf8[i] >= 48 && utf8[i] <= 57 { i = utf8.index(after: i) }
                guard i > s0, i < limit, utf8[i] == 47 else { return nil }
                i = utf8.index(after: i)
                let s1 = i
                while i < limit, utf8[i] >= 48 && utf8[i] <= 57 { i = utf8.index(after: i) }
                return i > s1 ? i : nil
            case .notCloseParen:
                while i < limit {
                    let b = utf8[i]
                    if b == 41 || b == 10 || b == 13 { break }
                    i = utf8.index(after: i)
                }
                return i > start ? i : nil
            case .identChars:
                while i < limit, isIdentByte(utf8[i]) { i = utf8.index(after: i) }
                return i > start ? i : nil
            case .anyNonEmpty, .anyOptional:
                return nil
            }
        }

        @inline(__always)
        private static func isIdentByte(_ b: UInt8) -> Bool {
            (b >= 97 && b <= 122) || (b >= 65 && b <= 90) || (b >= 48 && b <= 57)
                || b == 46 || b == 95 || b == 45
        }
    }
}
