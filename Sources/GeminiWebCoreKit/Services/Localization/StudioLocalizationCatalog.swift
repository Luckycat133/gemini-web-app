import Foundation

/// 6-language localization catalog for Gemini Web Studio (`en`, `zh-Hans`, `zh-Hant`, `ja`, `ko`, `es`).
/// English and Simplified Chinese are supplied at call sites via `lang.text(zh:en:)`; this catalog maps the
/// English source string to Traditional Chinese, Japanese, Korean, and Spanish. Per-language tables live in
/// `StudioLocalization+ZhHant.swift`, `+Ja.swift`, `+Ko.swift`, and `+Es.swift`.
public enum StudioLocalizationCatalog {
    public struct Entry: Sendable, Equatable {
        public let zhHant: String
        public let ja: String
        public let ko: String
        public let es: String

        public init(zhHant: String, ja: String, ko: String, es: String) {
            self.zhHant = zhHant
            self.ja = ja
            self.ko = ko
            self.es = es
        }

        public func value(for language: ResolvedStudioLanguage) -> String? {
            switch language {
            case .zhHant: return zhHant
            case .ja: return ja
            case .ko: return ko
            case .es: return es
            case .en, .zhHans: return nil
            }
        }
    }

    /// Ordered English regexes for interpolated runtime strings. First match wins, so specific patterns
    /// must precede general ones (e.g. `^Update (.+) Available$` before `^Update (.+)$`).
    public static let patternRegexes: [String] = [
        #"^Invalid gateway URL \(must start with http:// or https://\): (.+)$"#,
        #"^Gateway OK · (\d+)ms · (\d+) models ready \(v([^)]+)\)$"#,
        #"^Updated Web Task Auto-Approval \(enabled=(.+), prefer_conversation_allow=(.+)\)\.$"#,
        #"^Updated gateway scheduler \(concurrency=(\d+), max_queue=(.+)\)\.$"#,
        #"^Cookie refresh failed: (.+)$"#,
        #"^Update check: (.+)$"#,
        #"^New release (.+) is ready for one-click hot update\.$"#,
        #"^Update available: (\d+) new commit\(s\) on origin/main\.$"#,
        #"^Gemini Web Studio is up to date \((.+)\)\.$"#,
        #"^(\d+)s ago$"#,
        #"^(\d+)m ago$"#,
        #"^(\d+)h ago$"#,
        #"^Update (.+) Available$"#,
        #"^Update (.+)$"#,
        #"^(\d+) errors$"#,
        #"^(\d+) tools$"#,
        #"^Retried (\d+)x(.*)$"#,
        #"^(.+) · thinking (.+) · in (.+) / out (.+)$"#,
        #"^wait (.+)$"#,
        #"^(\d+) warn/err$"#,
        #"^Adjust the level or search filter, or reveal the raw (.+) log file in Finder\.$"#,
        #"^(\d+) models$"#,
        #"^(\d+/\d+) · (\d+)q$"#,
        #"^(\d+) err$"#,
        #"^(.+) hit$"#,
        #"^Synced (.+)$"#,
        #"^Version (.+)$"#,
        #"^Install (.+) CLI$"#,
        #"^Last scan (.+)$"#,
        #"^Local Anthropic & OpenAI HTTP API \((.+)\)$"#,
        #"^CLI binary not found at (.+)$"#,
        #"^Registered in (\d+) of (\d+) detected MCP client\(s\)$"#,
        #"^Gateway reported status \"(.+)\"\.$"#,
        #"^([a-zA-Z0-9._-]+): (\d+)s$"#,
        #"^Gateway session auth needs attention \((.+)\) — refresh browser cookies\.$"#,
        #"^max (\d+)$"#,
        #"^(\d+) queued · (.+)$"#,
        #"^(\d+) hits · (\d+) misses$"#,
        #"^Reset (.+)$"#,
        #"^Up (.+)$"#,
        #"^(.+) credits$"#,
        #"^(\d+) req · avg (.+)$"#,
        #"^(\d+) ok · (\d+) err$"#,
        #"^avg (.+)$"#,
        #"^in (.+) · out (.+) · cached (.+)$"#,
        #"^oldest running (.+)$"#,
        #"^oldest queued (.+)$"#,
        #"^Drag (.+) straight up into Accessibility / System & App Protection above \(if already listed, remove with '-' and re-drop\)\.$"#,
        #"^Step 2 of 2: Inside Full Disk Access — drag (.+) straight up into the list$"#,
        #"^If System Settings stopped on Privacy & Security, click \"Full Disk Access\" first, then drag (.+) up into the list\.$"#,
        #"^Enable (.+) automation access for Gemini in the list above\.$"#,
        #"^Active \((.+)\) — preserved automatically across hot updates\.$"#,
        #"^Granted for (.+)\.$"#,
        #"^Updated (.+)$"#,
        #"^(.+) · mode=(.+) · verified=(.+)$"#,
        #"^PS (\d+) models$"#,
        #"^Active (\d+/\d+)$"#,
        #"^Queued (\d+)$"#,
        #"^Running \((\d+)\)$"#,
        #"^Queued FIFO \((\d+)\)$"#,
        #"^(.+) · thinking: (.+)$"#,
        #"^Running (.+)$"#,
        #"^Waited (.+)$"#,
        #"^helium & auto share open slots; active per-model lane limits: (.+)\.$"#,
        #"^Hot Update (.*)$"#,
        #"^New Release (.*) Available$"#,
        #"^Update Available \((\d+) new commits\)$"#,
        #"^Running build is newer than the latest published GitHub Release (.+)\.$"#,
        #"^Up to date with GitHub Releases (.+)$"#,
        #"^Certificate: (.+)\. Future hot updates re-sign with this identity so macOS preserves permissions\.$"#,
        #"^Failed to launch Terminal for signing setup: (.+)$"#,
        #"^Other undetected clients \((\d+)\)$"#,
        #"^(\d+)% left$"#,
        #"^up (.+)$"#,
        #"^Launch at Login state mismatch \(expected (.+), observed (.+)\)\.$"#,
        #"^current state: (.+)$"#,
        #"^Active (.+)$"#,
        #"^Approved (.+)$"#,
        #"^(\d+) completed$"#,
        #"^(\d+) ok · (\d+) partial · (\d+) err$"#,
        #"^(\d+) active/err$"#,
        #"^(\d+) cancelled$"#,
        #"^(\d+) running · (\d+) partial$"#,
        #"^(.+) (\d+)s$"#,
        #"^(\d+) archived$"#,
        #"^(\d+) ok$"#,
        #"^(\d+) failed$"#,
        #"^(\d+) running · (\d+) pending$"#,
        #"^(\d+) retries$"#,
        #"^(\d+) active sessions$"#,
        #"^(\d+)% reserve$"#,
        #"^Upstream abuse guard paused \((\d+)s remaining\) — gateway will resume automatically\.$"#,
        #"^Upstream block streak \((\d+)\) — gateway protection active\.$"#,
        #"^amnesia (\d+) · refusal (\d+)$"#,
        #"^amnesia (\d+)$"#,
        #"^refusal (\d+)$"#,
        #"^(\d+) archived · (\d+) retained$"#,
        #"^(\d+) · (\d+) retained$"#,
        #"^(\d+) ok · (\d+) active · (\d+) err$"#,
        #"^(\d+) ok · (\d+) active$"#,
        #"^in (\d+) / out (\d+) / cached (\d+)$"#,
        #"^in (\d+) / out (\d+)$"#,
    ]

    static func exactTable(for language: ResolvedStudioLanguage) -> [String: String]? {
        switch language {
        case .zhHant: return zhHantExact
        case .ja: return jaExact
        case .ko: return koExact
        case .es: return esExact
        case .en, .zhHans: return nil
        }
    }

    static func patternTable(for language: ResolvedStudioLanguage) -> [String: String]? {
        switch language {
        case .zhHant: return zhHantPatterns
        case .ja: return jaPatterns
        case .ko: return koPatterns
        case .es: return esPatterns
        case .en, .zhHans: return nil
        }
    }

    /// Combined view of every exact translation present in all four tables (used by coverage tests).
    public static let exactTranslations: [String: Entry] = {
        var result: [String: Entry] = [:]
        for (key, zhHant) in zhHantExact {
            guard let ja = jaExact[key], let ko = koExact[key], let es = esExact[key] else { continue }
            result[key] = Entry(zhHant: zhHant, ja: ja, ko: ko, es: es)
        }
        return result
    }()

    public static func translate(_ english: String, to language: ResolvedStudioLanguage) -> String {
        guard let exact = exactTable(for: language), let patterns = patternTable(for: language) else {
            return english
        }
        if let localized = exact[english] {
            return localized
        }
        let fullRange = NSRange(english.startIndex..., in: english)
        for compiled in compiledPatterns {
            guard let template = patterns[compiled.source],
                  compiled.regex.firstMatch(in: english, range: fullRange) != nil
            else { continue }
            return compiled.regex.stringByReplacingMatches(
                in: english,
                range: fullRange,
                withTemplate: template
            )
        }
        return english
    }

    private struct CompiledPattern: @unchecked Sendable {
        let source: String
        let regex: NSRegularExpression
    }

    private static let compiledPatterns: [CompiledPattern] = patternRegexes.compactMap { source in
        guard let regex = try? NSRegularExpression(pattern: source) else { return nil }
        return CompiledPattern(source: source, regex: regex)
    }
}
