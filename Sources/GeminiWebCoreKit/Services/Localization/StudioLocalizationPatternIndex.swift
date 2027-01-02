import Foundation

/// Pre-indexed, zero-ICU fast-path dispatcher for `StudioLocalizationCatalog.translate(_:to:)`.
///
/// Compiles literal-separated `^...$` patterns into pure-Swift UTF-8 slice matchers (with automatic
/// `NSRegularExpression` fallback for any general regex) and buckets them by leading ASCII byte or
/// leading digit (`^(\d+)`) so both matched and unmatched strings avoid Foundation/ICU bridging.
struct LanguagePatternIndex: @unchecked Sendable {
    enum CaptureKind {
        case digits          // (\d+)
        case anyNonEmpty     // (.+)
        case anyOptional     // (.*)
        case notCloseParen   // ([^)]+)
        case digitsSlash     // (\d+/\d+)
        case identChars      // ([a-zA-Z0-9._-]+)
    }

    enum TemplatePart {
        case literal(String)
        case capture(Int) // 0-based index into captures
    }

    private struct Entry {
        let fast: FastMatcher?
        let regex: NSRegularExpression
        let template: String
        let requiredPrefix: [UInt8]?
        let requiredSuffix: [UInt8]?
        let requiredAnchor: [UInt8]?
    }

    private let digitEntries: [Entry]
    private let literalBuckets: [UInt8: [Entry]]
    private let wildcardEntries: [Entry]

    init(orderedPatterns: [String], templates: [String: String]) {
        var digits: [Entry] = []
        var byByte: [UInt8: [Entry]] = [:]
        var wildcards: [Entry] = []

        for source in orderedPatterns {
            guard let template = templates[source],
                  let regex = try? NSRegularExpression(pattern: source) else { continue }
            let fast = FastMatcher.compile(source: source, template: template)
            let meta = Self.analyzePattern(source, fast: fast)
            let entry = Entry(
                fast: fast,
                regex: regex,
                template: template,
                requiredPrefix: meta.prefix,
                requiredSuffix: meta.suffix,
                requiredAnchor: meta.anchor
            )
            if meta.startsWithDigit {
                digits.append(entry)
            } else if let firstByte = meta.firstLiteralByte {
                byByte[firstByte, default: []].append(entry)
            } else {
                wildcards.append(entry)
            }
        }

        self.digitEntries = digits
        self.literalBuckets = byByte
        self.wildcardEntries = wildcards
    }

    func translate(_ english: String) -> String {
        guard let firstByte = english.utf8.first else { return english }

        if firstByte >= 48 && firstByte <= 57 {
            if let hit = matchAndReplace(in: english, entries: digitEntries) {
                return hit
            }
        } else if let bucket = literalBuckets[firstByte] {
            if let hit = matchAndReplace(in: english, entries: bucket) {
                return hit
            }
        }

        if let hit = matchAndReplace(in: english, entries: wildcardEntries) {
            return hit
        }
        return english
    }

    private func matchAndReplace(in english: String, entries: [Entry]) -> String? {
        var fullRange: NSRange?
        for entry in entries {
            if let fast = entry.fast {
                if let rendered = fast.matchAndRender(english) {
                    return rendered
                }
                continue
            }
            if let prefix = entry.requiredPrefix, !Self.utf8HasPrefix(english, prefix) { continue }
            if let suffix = entry.requiredSuffix, !Self.utf8HasSuffix(english, suffix) { continue }
            if let anchor = entry.requiredAnchor, !Self.utf8Contains(english, anchor) { continue }
            let range = fullRange ?? NSRange(english.startIndex..., in: english)
            fullRange = range
            if let match = entry.regex.firstMatch(in: english, range: range) {
                return entry.regex.replacementString(for: match, in: english, offset: 0, template: entry.template)
            }
        }
        return nil
    }

    private struct PatternMeta {
        let startsWithDigit: Bool
        let firstLiteralByte: UInt8?
        let prefix: [UInt8]?
        let suffix: [UInt8]?
        let anchor: [UInt8]?
    }

    private static func analyzePattern(_ source: String, fast: FastMatcher?) -> PatternMeta {
        if let fast {
            let prefix = fast.literals[0]
            let suffix = fast.literals[fast.captures.count]
            if prefix.isEmpty && (fast.captures.first == .digits || fast.captures.first == .digitsSlash) {
                return PatternMeta(startsWithDigit: true, firstLiteralByte: nil, prefix: nil, suffix: suffix.isEmpty ? nil : suffix, anchor: nil)
            }
            if let first = prefix.first {
                return PatternMeta(startsWithDigit: false, firstLiteralByte: first, prefix: prefix, suffix: suffix.isEmpty ? nil : suffix, anchor: nil)
            }
            return PatternMeta(startsWithDigit: false, firstLiteralByte: nil, prefix: nil, suffix: suffix.isEmpty ? nil : suffix, anchor: nil)
        }
        let body = source.hasPrefix("^") ? String(source.dropFirst()) : source
        let prefixStr = extractLeadingLiteral(from: body)
        let prefixBytes = Array(prefixStr.utf8)
        let anchorStr = extractLongestLiteralAnchor(from: body)
        return PatternMeta(
            startsWithDigit: body.hasPrefix(#"(\d+"#),
            firstLiteralByte: prefixBytes.first,
            prefix: prefixBytes.count >= 2 ? prefixBytes : nil,
            suffix: nil,
            anchor: anchorStr.map { Array($0.utf8) }
        )
    }

    private static func extractLeadingLiteral(from body: String) -> String {
        var out = ""
        var i = body.startIndex
        while i < body.endIndex {
            let ch = body[i]
            if ch == "\\" {
                let next = body.index(after: i)
                guard next < body.endIndex else { break }
                let esc = body[next]
                if #"().[]+?*$^|\"#.contains(esc) { out.append(esc); i = body.index(after: next); continue }
                break
            }
            if "(.[]+?*$^|".contains(ch) { break }
            out.append(ch)
            i = body.index(after: i)
        }
        return out
    }

    private static func extractLongestLiteralAnchor(from body: String) -> String? {
        var best = ""
        var cur = ""
        var depth = 0
        var i = body.startIndex
        func flush() { if cur.count > best.count { best = cur }; cur = "" }
        while i < body.endIndex {
            let ch = body[i]
            if ch == "\\" {
                let next = body.index(after: i)
                guard next < body.endIndex else { break }
                if depth == 0 && #"().[]+?*$^|\"#.contains(body[next]) { cur.append(body[next]) } else { flush() }
                i = body.index(after: next); continue
            }
            if ch == "(" { flush(); depth += 1 }
            else if ch == ")" { flush(); depth = max(0, depth - 1) }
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
        let u = s.utf8
        guard u.count >= prefix.count else { return false }
        var i = u.startIndex
        for b in prefix {
            if u[i] != b { return false }
            i = u.index(after: i)
        }
        return true
    }

    private static func utf8HasSuffix(_ s: String, _ suffix: [UInt8]) -> Bool {
        let u = s.utf8
        guard u.count >= suffix.count else { return false }
        var i = u.endIndex
        for b in suffix.reversed() {
            i = u.index(before: i)
            if u[i] != b { return false }
        }
        return true
    }

    private static func utf8Contains(_ s: String, _ needle: [UInt8]) -> Bool {
        let h = s.utf8
        let nCount = needle.count
        guard nCount > 0, h.count >= nCount else { return false }
        let first = needle[0]
        let limit = h.count - nCount
        var i = h.startIndex
        for _ in 0...limit {
            if h[i] == first {
                var hi = h.index(after: i)
                var matched = true
                for j in 1..<nCount {
                    if h[hi] != needle[j] { matched = false; break }
                    hi = h.index(after: hi)
                }
                if matched { return true }
            }
            i = h.index(after: i)
        }
        return false
    }
}
