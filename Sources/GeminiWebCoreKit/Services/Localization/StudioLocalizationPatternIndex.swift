import Foundation

/// Pre-indexed, zero-ICU fast-path dispatcher for `StudioLocalizationCatalog.translate(_:to:)`.
struct LanguagePatternIndex: @unchecked Sendable {
    private enum CaptureKind { case digits, anyNonEmpty, anyOptional, notCloseParen, digitsSlash, identChars }
    private enum TemplatePart { case literal(String), capture(Int) }

    private struct FastMatcher {
        let literals: [[UInt8]]
        let captures: [CaptureKind]
        let templateParts: [TemplatePart]

        func matchAndRender(_ english: String) -> String? {
            let u = english.utf8
            let prefix = literals[0], suffix = literals[captures.count]
            guard u.count >= prefix.count + suffix.count else { return nil }
            var cursor = u.startIndex
            for b in prefix { if u[cursor] != b { return nil }; cursor = u.index(after: cursor) }
            var endLimit = u.endIndex
            for b in suffix.reversed() { endLimit = u.index(before: endLimit); if u[endLimit] != b { return nil } }

            var slices: [(String.Index, String.Index)] = []
            slices.reserveCapacity(captures.count)
            for i in 0..<captures.count {
                let start = cursor
                if i == captures.count - 1 {
                    guard Self.validate(u, from: start, to: endLimit, kind: captures[i]) else { return nil }
                    cursor = endLimit
                    slices.append((start, endLimit))
                } else {
                    guard let capEnd = Self.scanUnambiguous(u, from: start, limit: endLimit, kind: captures[i]) else { return nil }
                    var sepCur = capEnd
                    for b in literals[i + 1] {
                        guard sepCur < endLimit, u[sepCur] == b else { return nil }
                        sepCur = u.index(after: sepCur)
                    }
                    cursor = sepCur
                    slices.append((start, capEnd))
                }
            }
            guard cursor == endLimit else { return nil }
            var out = ""
            out.reserveCapacity(u.count + 16)
            for part in templateParts {
                switch part {
                case .literal(let s): out.append(s)
                case .capture(let idx) where idx < slices.count: out.append(contentsOf: english[slices[idx].0..<slices[idx].1])
                default: break
                }
            }
            return out
        }

        static func compile(source: String, template: String) -> FastMatcher? {
            guard source.hasPrefix("^"), source.hasSuffix("$") else { return nil }
            let body = source[source.index(after: source.startIndex)..<source.index(before: source.endIndex)]
            var literals: [[UInt8]] = [], captures: [CaptureKind] = [], cur = "", i = body.startIndex
            while i < body.endIndex {
                let ch = body[i]
                if ch == "\\" {
                    let next = body.index(after: i)
                    guard next < body.endIndex, #"().[]+?*$^|\"#.contains(body[next]) else { return nil }
                    cur.append(body[next]); i = body.index(after: next); continue
                }
                if ch == "(" {
                    let rem = body[i...]
                    let specs: [(String, CaptureKind)] = [
                        (#"(\d+/\d+)"#, .digitsSlash), (#"(\d+)"#, .digits), (#"(.+)"#, .anyNonEmpty),
                        (#"(.*)"#, .anyOptional), (#"([^)]+)"#, .notCloseParen), (#"([a-zA-Z0-9._-]+)"#, .identChars),
                    ]
                    guard let hit = specs.first(where: { rem.hasPrefix($0.0) }) else { return nil }
                    literals.append(Array(cur.utf8)); cur = ""; captures.append(hit.1)
                    i = body.index(i, offsetBy: hit.0.count); continue
                }
                if ".[]+?*$^|)".contains(ch) { return nil }
                cur.append(ch); i = body.index(after: i)
            }
            literals.append(Array(cur.utf8))
            guard !captures.isEmpty else { return nil }
            for k in 0..<max(0, captures.count - 1) {
                if captures[k] == .anyNonEmpty || captures[k] == .anyOptional { return nil }
            }
            var parts: [TemplatePart] = [], tCur = "", ti = template.startIndex
            while ti < template.endIndex {
                let ch = template[ti]
                if ch == "\\" {
                    let next = template.index(after: ti); guard next < template.endIndex else { return nil }
                    tCur.append(template[next]); ti = template.index(after: next); continue
                }
                if ch == "$" {
                    let next = template.index(after: ti)
                    guard next < template.endIndex, let d = template[next].wholeNumberValue, d >= 1 else { return nil }
                    if !tCur.isEmpty { parts.append(.literal(tCur)); tCur = "" }
                    parts.append(.capture(d - 1)); ti = template.index(after: next); continue
                }
                tCur.append(ch); ti = template.index(after: ti)
            }
            if !tCur.isEmpty { parts.append(.literal(tCur)) }
            return FastMatcher(literals: literals, captures: captures, templateParts: parts)
        }

        private static func isIdent(_ b: UInt8) -> Bool {
            (b >= 97 && b <= 122) || (b >= 65 && b <= 90) || (b >= 48 && b <= 57) || b == 46 || b == 95 || b == 45
        }

        private static func validate(_ u: String.UTF8View, from s: String.Index, to e: String.Index, kind: CaptureKind) -> Bool {
            if kind != .anyOptional && s >= e { return false }
            if kind == .digitsSlash {
                var i = s, d1 = 0, d2 = 0
                while i < e, u[i] >= 48 && u[i] <= 57 { d1 += 1; i = u.index(after: i) }
                guard d1 > 0, i < e, u[i] == 47 else { return false }
                i = u.index(after: i)
                while i < e, u[i] >= 48 && u[i] <= 57 { d2 += 1; i = u.index(after: i) }
                return d2 > 0 && i == e
            }
            var i = s
            while i < e {
                let b = u[i]
                let ok: Bool = switch kind {
                case .anyOptional, .anyNonEmpty: b != 10 && b != 13
                case .digits: b >= 48 && b <= 57
                case .notCloseParen: b != 41 && b != 10 && b != 13
                case .identChars: isIdent(b)
                case .digitsSlash: false
                }
                if !ok { return false }
                i = u.index(after: i)
            }
            return true
        }

        private static func scanUnambiguous(_ u: String.UTF8View, from s: String.Index, limit: String.Index, kind: CaptureKind) -> String.Index? {
            var i = s
            switch kind {
            case .digits:
                while i < limit, u[i] >= 48 && u[i] <= 57 { i = u.index(after: i) }
                return i > s ? i : nil
            case .digitsSlash:
                while i < limit, u[i] >= 48 && u[i] <= 57 { i = u.index(after: i) }
                guard i > s, i < limit, u[i] == 47 else { return nil }
                i = u.index(after: i); let s1 = i
                while i < limit, u[i] >= 48 && u[i] <= 57 { i = u.index(after: i) }
                return i > s1 ? i : nil
            case .notCloseParen:
                while i < limit, u[i] != 41 && u[i] != 10 && u[i] != 13 { i = u.index(after: i) }
                return i > s ? i : nil
            case .identChars:
                while i < limit, isIdent(u[i]) { i = u.index(after: i) }
                return i > s ? i : nil
            case .anyNonEmpty, .anyOptional: return nil
            }
        }
    }

    private struct Entry {
        let fast: FastMatcher?
        let regex: NSRegularExpression
        let template: String
        let requiredPrefix: [UInt8]?
        let requiredAnchor: [UInt8]?
    }

    private let digitEntries: [Entry]
    private let literalBuckets: [UInt8: [Entry]]
    private let wildcardEntries: [Entry]

    init(orderedPatterns: [String], templates: [String: String]) {
        var digits: [Entry] = [], byByte: [UInt8: [Entry]] = [:], wildcards: [Entry] = []
        for source in orderedPatterns {
            guard let template = templates[source], let regex = try? NSRegularExpression(pattern: source) else { continue }
            let fast = FastMatcher.compile(source: source, template: template)
            let (isDigit, firstByte, prefix, anchor): (Bool, UInt8?, [UInt8]?, [UInt8]?) = {
                if let fast {
                    let p = fast.literals[0]
                    if p.isEmpty && (fast.captures.first == .digits || fast.captures.first == .digitsSlash) { return (true, nil, nil, nil) }
                    return (false, p.first, p.isEmpty ? nil : p, nil)
                }
                let body = source.hasPrefix("^") ? String(source.dropFirst()) : source
                var lit = "", i = body.startIndex
                while i < body.endIndex {
                    let ch = body[i]
                    if ch == "\\" { let n = body.index(after: i); guard n < body.endIndex, #"().[]+?*$^|\"#.contains(body[n]) else { break }; lit.append(body[n]); i = body.index(after: n); continue }
                    if "(.[]+?*$^|".contains(ch) { break }
                    lit.append(ch); i = body.index(after: i)
                }
                let pb = Array(lit.utf8)
                return (body.hasPrefix(#"(\d+"#), pb.first, pb.count >= 2 ? pb : nil, Self.longestAnchor(in: body).map { Array($0.utf8) })
            }()
            let entry = Entry(fast: fast, regex: regex, template: template, requiredPrefix: prefix, requiredAnchor: anchor)
            if isDigit { digits.append(entry) }
            else if let firstByte { byByte[firstByte, default: []].append(entry) }
            else { wildcards.append(entry) }
        }
        self.digitEntries = digits; self.literalBuckets = byByte; self.wildcardEntries = wildcards
    }

    func translate(_ english: String) -> String {
        guard let first = english.utf8.first else { return english }
        if first >= 48 && first <= 57, let hit = match(english, entries: digitEntries) { return hit }
        if let bucket = literalBuckets[first], let hit = match(english, entries: bucket) { return hit }
        return match(english, entries: wildcardEntries) ?? english
    }

    private func match(_ english: String, entries: [Entry]) -> String? {
        var fullRange: NSRange?
        for e in entries {
            if let fast = e.fast { if let out = fast.matchAndRender(english) { return out }; continue }
            if let p = e.requiredPrefix, !Self.utf8HasPrefix(english, p) { continue }
            if let a = e.requiredAnchor, !Self.utf8Contains(english, a) { continue }
            let range = fullRange ?? NSRange(english.startIndex..., in: english)
            fullRange = range
            if let m = e.regex.firstMatch(in: english, range: range) {
                return e.regex.replacementString(for: m, in: english, offset: 0, template: e.template)
            }
        }
        return nil
    }

    private static func longestAnchor(in body: String) -> String? {
        var best = "", cur = "", depth = 0, i = body.startIndex
        func flush() { if cur.count > best.count { best = cur }; cur = "" }
        while i < body.endIndex {
            let ch = body[i]
            if ch == "\\" {
                let n = body.index(after: i); guard n < body.endIndex else { break }
                if depth == 0 && #"().[]+?*$^|\"#.contains(body[n]) { cur.append(body[n]) } else { flush() }
                i = body.index(after: n); continue
            }
            if ch == "(" { flush(); depth += 1 } else if ch == ")" { flush(); depth = max(0, depth - 1) }
            else if depth == 0 {
                if "$|.".contains(ch) { flush() }
                else if "*?+{".contains(ch) { if !cur.isEmpty { cur.removeLast() }; flush() }
                else { cur.append(ch) }
            }
            i = body.index(after: i)
        }
        flush()
        return best.count >= 2 ? best : nil
    }

    private static func utf8HasPrefix(_ s: String, _ prefix: [UInt8]) -> Bool {
        let u = s.utf8; guard u.count >= prefix.count else { return false }
        var i = u.startIndex
        for b in prefix { if u[i] != b { return false }; i = u.index(after: i) }
        return true
    }

    private static func utf8Contains(_ s: String, _ needle: [UInt8]) -> Bool {
        let h = s.utf8; guard !needle.isEmpty, h.count >= needle.count else { return false }
        var i = h.startIndex
        for _ in 0...(h.count - needle.count) {
            if h[i] == needle[0] {
                var hi = h.index(after: i), ok = true
                for j in 1..<needle.count { if h[hi] != needle[j] { ok = false; break }; hi = h.index(after: hi) }
                if ok { return true }
            }
            i = h.index(after: i)
        }
        return false
    }
}
