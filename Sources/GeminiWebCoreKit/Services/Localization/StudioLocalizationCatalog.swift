import Foundation

/// 6-language localization catalog for Gemini Web Studio (`en`, `zh-Hans`, `zh-Hant`, `ja`, `ko`, `es`).
/// English and Simplified Chinese are supplied at call sites via `lang.text(zh:en:)`; bundled JSON
/// (`Resources/Localization/catalog.json`) supplies Traditional Chinese, Japanese, Korean, and Spanish.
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

    private struct LocaleBundle: Decodable {
        let exact: [String: String]
        let patterns: [String: String]
    }

    private struct CatalogPayload: Decodable {
        let patternRegexes: [String]
        let locales: [String: LocaleBundle]
    }

    private static let payload: CatalogPayload = {
        guard let url = Bundle.module.url(forResource: "catalog", withExtension: "json")
            ?? Bundle.module.url(forResource: "catalog", withExtension: "json", subdirectory: "Localization"),
              let data = try? Data(contentsOf: url),
              let decoded = try? JSONDecoder().decode(CatalogPayload.self, from: data)
        else {
            return CatalogPayload(patternRegexes: [], locales: [:])
        }
        return decoded
    }()

    public static var patternRegexes: [String] { payload.patternRegexes }

    static var zhHantExact: [String: String] { payload.locales["zh-Hant"]?.exact ?? [:] }

    static func exactTable(for language: ResolvedStudioLanguage) -> [String: String]? {
        payload.locales[language.rawValue]?.exact
    }

    static func patternTable(for language: ResolvedStudioLanguage) -> [String: String]? {
        payload.locales[language.rawValue]?.patterns
    }

    public static let exactTranslations: [String: Entry] = {
        guard let zhHant = exactTable(for: .zhHant),
              let ja = exactTable(for: .ja),
              let ko = exactTable(for: .ko),
              let es = exactTable(for: .es)
        else { return [:] }
        var result: [String: Entry] = [:]
        result.reserveCapacity(zhHant.count)
        for (key, zhHantVal) in zhHant {
            guard let jaVal = ja[key], let koVal = ko[key], let esVal = es[key] else { continue }
            result[key] = Entry(zhHant: zhHantVal, ja: jaVal, ko: koVal, es: esVal)
        }
        return result
    }()

    public static func translate(_ english: String, to language: ResolvedStudioLanguage) -> String {
        guard let exact = exactTable(for: language), let index = patternIndex(for: language) else {
            return english
        }
        return exact[english] ?? index.translate(english)
    }

    private static let zhHantIndex = LanguagePatternIndex(orderedPatterns: patternRegexes, templates: patternTable(for: .zhHant) ?? [:])
    private static let jaIndex = LanguagePatternIndex(orderedPatterns: patternRegexes, templates: patternTable(for: .ja) ?? [:])
    private static let koIndex = LanguagePatternIndex(orderedPatterns: patternRegexes, templates: patternTable(for: .ko) ?? [:])
    private static let esIndex = LanguagePatternIndex(orderedPatterns: patternRegexes, templates: patternTable(for: .es) ?? [:])

    private static func patternIndex(for language: ResolvedStudioLanguage) -> LanguagePatternIndex? {
        switch language {
        case .zhHant: return zhHantIndex
        case .ja: return jaIndex
        case .ko: return koIndex
        case .es: return esIndex
        case .en, .zhHans: return nil
        }
    }
}
