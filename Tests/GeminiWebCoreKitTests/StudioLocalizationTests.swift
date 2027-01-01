import Foundation
import Testing
import XCTest
@testable import GeminiWebCoreKit

struct StudioLocalizationTests {
    @Test
    func systemLanguageResolvesAllSixLocalesRegionalVariantsAndPriorityOrder() {
        // Explicit modes always resolve to themselves
        #expect(AppLanguageMode.en.resolved(preferredLanguages: ["ja-JP"]) == .en)
        #expect(AppLanguageMode.zhHans.resolved(preferredLanguages: ["en-US"]) == .zhHans)
        #expect(AppLanguageMode.zhHant.resolved(preferredLanguages: ["en-US"]) == .zhHant)
        #expect(AppLanguageMode.ja.resolved(preferredLanguages: ["en-US"]) == .ja)
        #expect(AppLanguageMode.ko.resolved(preferredLanguages: ["en-US"]) == .ko)
        #expect(AppLanguageMode.es.resolved(preferredLanguages: ["en-US"]) == .es)

        // System auto-resolution across all 6 languages & regional variants
        #expect(AppLanguageMode.system.resolved(preferredLanguages: ["zh-Hans-CN"]) == .zhHans)
        #expect(AppLanguageMode.system.resolved(preferredLanguages: ["zh-SG"]) == .zhHans)
        #expect(AppLanguageMode.system.resolved(preferredLanguages: ["zh"]) == .zhHans)
        #expect(AppLanguageMode.system.resolved(preferredLanguages: ["zh-Hant-TW"]) == .zhHant)
        #expect(AppLanguageMode.system.resolved(preferredLanguages: ["zh-TW"]) == .zhHant)
        #expect(AppLanguageMode.system.resolved(preferredLanguages: ["zh-HK"]) == .zhHant)
        #expect(AppLanguageMode.system.resolved(preferredLanguages: ["zh-MO"]) == .zhHant)
        #expect(AppLanguageMode.system.resolved(preferredLanguages: ["zh_Hant"]) == .zhHant)
        #expect(AppLanguageMode.system.resolved(preferredLanguages: ["ja-JP"]) == .ja)
        #expect(AppLanguageMode.system.resolved(preferredLanguages: ["ko-KR"]) == .ko)
        #expect(AppLanguageMode.system.resolved(preferredLanguages: ["es-MX"]) == .es)
        #expect(AppLanguageMode.system.resolved(preferredLanguages: ["es-ES"]) == .es)
        #expect(AppLanguageMode.system.resolved(preferredLanguages: ["en-GB"]) == .en)

        // Fallback & priority ordering
        #expect(AppLanguageMode.system.resolved(preferredLanguages: ["fr-FR"]) == .en)
        #expect(AppLanguageMode.system.resolved(preferredLanguages: ["fr-FR", "ja-JP"]) == .ja)
        #expect(AppLanguageMode.system.resolved(preferredLanguages: ["de-DE", "ko-KR", "en-US"]) == .ko)
        #expect(AppLanguageMode.system.resolved(preferredLanguages: ["pt-BR", "zh-HK", "zh-Hans"]) == .zhHant)
        #expect(AppLanguageMode.system.resolved(preferredLanguages: ["it-IT", "es-419"]) == .es)
        #expect(AppLanguageMode.system.resolved(preferredLanguages: []) == .en)
    }

    @Test
    func everyStaticTextKeyAcrossSourcesHasDedicatedTranslationsInAllAddedLanguages() throws {
        // Locate repository root from this test file path: Tests/GeminiWebCoreKitTests/StudioLocalizationTests.swift
        let testFileURL = URL(fileURLWithPath: #filePath)
        let repoRoot = testFileURL
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let sourcesDir = repoRoot.appendingPathComponent("Sources")

        let fm = FileManager.default
        let enumerator = try #require(fm.enumerator(at: sourcesDir, includingPropertiesForKeys: nil))
        let pattern = #"\.text\(\s*zh:\s*"((?:[^"\\]|\\.|\\\([^)]*\))*)"\s*,\s*en:\s*"((?:[^"\\]|\\.|\\\([^)]*\))*)"\s*\)"#
        let regex = try NSRegularExpression(pattern: pattern, options: [.dotMatchesLineSeparators])

        var staticEnglishKeys = Set<String>()
        while let item = enumerator.nextObject() as? URL {
            guard item.pathExtension == "swift" else { continue }
            let content = try String(contentsOf: item, encoding: .utf8)
            let range = NSRange(content.startIndex..., in: content)
            for match in regex.matches(in: content, range: range) {
                guard let zhRange = Range(match.range(at: 1), in: content),
                      let enRange = Range(match.range(at: 2), in: content)
                else { continue }
                let zhRaw = String(content[zhRange])
                let enRaw = String(content[enRange])
                // Skip interpolated strings here (covered separately below)
                if zhRaw.contains(#"\("#) || enRaw.contains(#"\("#) {
                    continue
                }
                let unescapedEN = enRaw.replacingOccurrences(of: #"\""#, with: "\"")
                staticEnglishKeys.insert(unescapedEN)
            }
        }

        #expect(staticEnglishKeys.count >= 250)

        var missingKeys: [String] = []
        var emptyTranslations: [String] = []
        for key in staticEnglishKeys.sorted() {
            guard let entry = StudioLocalizationCatalog.exactTranslations[key] else {
                missingKeys.append(key)
                continue
            }
            for lang in [ResolvedStudioLanguage.zhHant, .ja, .ko, .es] {
                let value = entry.value(for: lang)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                if value.isEmpty {
                    emptyTranslations.append("\(lang.rawValue): \(key)")
                }
            }
        }

        #expect(missingKeys.isEmpty, "Missing catalog keys: \(missingKeys)")
        #expect(emptyTranslations.isEmpty, "Empty translations: \(emptyTranslations)")
    }

    @Test
    func perLanguageTablesStayAlignedAcrossExactKeysAndPatternRegexes() {
        let referenceKeys = Set(StudioLocalizationCatalog.zhHantExact.keys)
        let regexes = StudioLocalizationCatalog.patternRegexes
        #expect(Set(regexes).count == regexes.count, "Duplicate pattern regexes")

        for lang in [ResolvedStudioLanguage.zhHant, .ja, .ko, .es] {
            let exact = StudioLocalizationCatalog.exactTable(for: lang) ?? [:]
            let patterns = StudioLocalizationCatalog.patternTable(for: lang) ?? [:]
            #expect(Set(exact.keys) == referenceKeys, "\(lang.rawValue) exact keys drifted")
            #expect(Set(patterns.keys) == Set(regexes), "\(lang.rawValue) pattern keys drifted")
            #expect(!exact.values.contains { $0.trimmingCharacters(in: .whitespaces).isEmpty })
            #expect(!patterns.values.contains { $0.trimmingCharacters(in: .whitespaces).isEmpty })
        }
        #expect(StudioLocalizationCatalog.exactTranslations.count == referenceKeys.count)
        #expect(StudioLocalizationCatalog.exactTable(for: .en) == nil)
        #expect(StudioLocalizationCatalog.exactTable(for: .zhHans) == nil)
    }

    @Test
    func interpolatedRuntimeStringsTranslateCleanlyAcrossAllSixLanguages() {
        let samples: [(zh: String, en: String, preservedTokens: [String])] = [
            ("更新至 v0.5.3", "Update v0.5.3", ["v0.5.3"]),
            ("5 条错误", "5 errors", ["5"]),
            ("12 秒前", "12s ago", ["12"]),
            ("命中 8 · 未命中 2", "8 hits · 2 misses", ["8", "2"]),
            ("自愈重试 3 次", "3 retries", ["3"]),
            ("4 个活跃会话", "4 active sessions", ["4"]),
            ("保留阈值 10%", "10% reserve", ["10"]),
            ("上游风控保护暂停中（剩余 45 秒），网关将自动恢复。", "Upstream abuse guard paused (45s remaining) — gateway will resume automatically.", ["45"]),
            ("上游连续拦截 2 次，网关正在自动保护。", "Upstream block streak (2) — gateway protection active.", ["2"]),
            ("工具遗忘 2 · 拒答 1", "amnesia 2 · refusal 1", ["2", "1"]),
            ("已归档 5 · 保留 2", "5 archived · 2 retained", ["5", "2"]),
            ("完成 4 · 进行 1 · 失败 2", "4 ok · 1 active · 2 err", ["4", "1", "2"]),
            ("输入 120 / 输出 45 / 缓存 80", "in 120 / out 45 / cached 80", ["120", "45", "80"]),
            ("输入 120 / 输出 45", "in 120 / out 45", ["120", "45"]),
            ("网关连通正常 · 15ms · 4 个模型就绪 (v0.1.27)", "Gateway OK · 15ms · 4 models ready (v0.1.27)", ["15", "4", "v0.1.27"]),
            ("已在 3 个已检测 MCP 客户端中注册 2 个", "Registered in 2 of 3 detected MCP client(s)", ["2", "3"]),
            (
                "第 2 步 / 共 2 步：已进入完全磁盘访问权限 — 将下方 Gemini Web Studio.app 向上拖入列表并确认",
                "Step 2 of 2: Inside Full Disk Access — drag Gemini Web Studio.app straight up into the list",
                ["Gemini Web Studio.app"]
            ),
            (
                "证书：Local Cert。后续热更新将自动复用该身份，macOS 会永久保留辅助功能与完全磁盘访问权限。",
                "Certificate: Local Cert. Future hot updates re-sign with this identity so macOS preserves permissions.",
                ["Local Cert"]
            ),
        ]

        for sample in samples {
            for lang in [ResolvedStudioLanguage.zhHant, .ja, .ko, .es] {
                let translated = lang.text(zh: sample.zh, en: sample.en)
                #expect(translated != sample.en, "Expected dedicated \(lang.rawValue) translation for \(sample.en)")
                #expect(!translated.contains("$1") && !translated.contains("$2"))
                for token in sample.preservedTokens {
                    #expect(translated.contains(token), "Expected \(token) in \(lang.rawValue): \(translated)")
                }
            }
        }
    }

    @Test
    func catalogFallbackAndPatternMatching() {
        #expect(StudioLocalizationCatalog.translate("Raw English", to: .en) == "Raw English")
        #expect(StudioLocalizationCatalog.translate("Raw English", to: .zhHans) == "Raw English")
        #expect(StudioLocalizationCatalog.translate("Unmatched runtime message", to: .ja) == "Unmatched runtime message")

        let translatedUpdate = StudioLocalizationCatalog.translate("Update 1.2.3 Available", to: .es)
        #expect(!translatedUpdate.isEmpty)
        #expect(translatedUpdate != "Update 1.2.3 Available")

        #expect(AppLanguageMode.system.displayName(in: .en) == "Follow System")
        #expect(AppLanguageMode.system.displayName(in: .zhHans) == "跟随系统")
        #expect(AppLanguageMode.es.displayName(in: .es) == "Español")
        #expect(ResolvedStudioLanguage.zhHans.isChinese)
        #expect(ResolvedStudioLanguage.zhHant.isChinese)
        #expect(!ResolvedStudioLanguage.en.isChinese)
    }

    @Test
    func everyInterpolatedTextCallMatchesCatalogPatternAcrossAllAddedLanguages() throws {
        let testFileURL = URL(fileURLWithPath: #filePath)
        let repoRoot = testFileURL
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let sourcesDir = repoRoot.appendingPathComponent("Sources")

        let fm = FileManager.default
        let enumerator = try #require(fm.enumerator(at: sourcesDir, includingPropertiesForKeys: nil))
        let callPattern = #"\.text\(\s*zh:\s*"((?:[^"\\]|\\.|\\\((?:[^()]|\((?:[^()]|\([^)]*\))*\))*\))*)"\s*,\s*en:\s*"((?:[^"\\]|\\.|\\\((?:[^()]|\((?:[^()]|\([^)]*\))*\))*\))*)"\s*\)"#
        let callRegex = try NSRegularExpression(pattern: callPattern, options: [.dotMatchesLineSeparators])
        let interpRegex = try NSRegularExpression(pattern: #"\\\((?:[^()]|\((?:[^()]|\([^)]*\))*\))*\)"#)

        var interpolatedEN = Set<String>()
        while let item = enumerator.nextObject() as? URL {
            guard item.pathExtension == "swift" else { continue }
            let content = try String(contentsOf: item, encoding: .utf8)
            let range = NSRange(content.startIndex..., in: content)
            for match in callRegex.matches(in: content, range: range) {
                guard let zhRange = Range(match.range(at: 1), in: content),
                      let enRange = Range(match.range(at: 2), in: content)
                else { continue }
                let zhRaw = String(content[zhRange])
                let enRaw = String(content[enRange])
                guard zhRaw.contains(#"\("#) || enRaw.contains(#"\("#) else { continue }
                let unescapedEN = enRaw
                    .replacingOccurrences(of: #"\""#, with: "\"")
                    .replacingOccurrences(of: #"\\\\"#, with: "\\")
                interpolatedEN.insert(unescapedEN)
            }
        }

        #expect(interpolatedEN.count >= 40)

        let compiledPatterns: [(source: String, regex: NSRegularExpression)] = try StudioLocalizationCatalog.patternRegexes.map { source in
            (source, try NSRegularExpression(pattern: source))
        }

        var unmatched: [String] = []
        var untranslated: [String] = []
        var leftoverTokens: [String] = []

        for template in interpolatedEN.sorted() {
            let sampleRange = NSRange(template.startIndex..., in: template)
            let sampleNum = interpRegex.stringByReplacingMatches(in: template, range: sampleRange, withTemplate: "42")
            let sampleStr = interpRegex.stringByReplacingMatches(in: template, range: sampleRange, withTemplate: "sample")

            let matchedSource = compiledPatterns.first { _, regex in
                let r1 = NSRange(sampleNum.startIndex..., in: sampleNum)
                let r2 = NSRange(sampleStr.startIndex..., in: sampleStr)
                return regex.firstMatch(in: sampleNum, range: r1) != nil || regex.firstMatch(in: sampleStr, range: r2) != nil
            }?.source

            guard let matchedSource else {
                unmatched.append(template)
                continue
            }

            for lang in [ResolvedStudioLanguage.zhHant, .ja, .ko, .es] {
                let patternTemplate = StudioLocalizationCatalog.patternTable(for: lang)?[matchedSource] ?? ""
                if patternTemplate.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    untranslated.append("\(lang.rawValue): \(template)")
                }
                let translatedNum = StudioLocalizationCatalog.translate(sampleNum, to: lang)
                if translatedNum.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || translatedNum == sampleNum {
                    untranslated.append("\(lang.rawValue): \(sampleNum)")
                }
                if translatedNum.contains("$1") || translatedNum.contains("$2") || translatedNum.contains("$3") {
                    leftoverTokens.append("\(lang.rawValue): \(translatedNum)")
                }
            }
        }

        #expect(unmatched.isEmpty, "Unmatched interpolated .text() calls: \(unmatched)")
        #expect(untranslated.isEmpty, "Untranslated interpolated .text() calls: \(untranslated)")
        #expect(leftoverTokens.isEmpty, "Leftover capture tokens: \(leftoverTokens)")
    }
}
