import Foundation
import Testing
@testable import GeminiWebCoreKit

struct StudioLocalizationTests {
    private static let addedLangs: [ResolvedStudioLanguage] = [.zhHant, .ja, .ko, .es]

    private func sourcesDirectory() -> URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Sources")
    }

    @Test
    func systemLanguageResolvesAllSixLocalesRegionalVariantsAndPriorityOrder() {
        for (mode, expected) in [(AppLanguageMode.en, ResolvedStudioLanguage.en), (.zhHans, .zhHans), (.zhHant, .zhHant), (.ja, .ja), (.ko, .ko), (.es, .es)] {
            #expect(mode.resolved(preferredLanguages: ["en-US", "ja-JP"]) == expected)
        }
        let cases: [([String], ResolvedStudioLanguage)] = [
            (["zh-Hans-CN"], .zhHans), (["zh-SG"], .zhHans), (["zh"], .zhHans),
            (["zh-Hant-TW"], .zhHant), (["zh-TW"], .zhHant), (["zh-HK"], .zhHant), (["zh-MO"], .zhHant), (["zh_Hant"], .zhHant),
            (["ja-JP"], .ja), (["ko-KR"], .ko), (["es-MX"], .es), (["es-ES"], .es), (["en-GB"], .en),
            (["fr-FR"], .en), (["fr-FR", "ja-JP"], .ja), (["de-DE", "ko-KR", "en-US"], .ko),
            (["pt-BR", "zh-HK", "zh-Hans"], .zhHant), (["it-IT", "es-419"], .es), ([], .en),
        ]
        for (langs, expected) in cases { #expect(AppLanguageMode.system.resolved(preferredLanguages: langs) == expected) }
    }

    @Test
    func perLanguageTablesStayAlignedAndFallbackCleanly() {
        let refKeys = Set(StudioLocalizationCatalog.zhHantExact.keys)
        let regexes = StudioLocalizationCatalog.patternRegexes
        #expect(Set(regexes).count == regexes.count)
        for lang in Self.addedLangs {
            let exact = StudioLocalizationCatalog.exactTable(for: lang) ?? [:]
            let patterns = StudioLocalizationCatalog.patternTable(for: lang) ?? [:]
            #expect(Set(exact.keys) == refKeys && Set(patterns.keys) == Set(regexes))
            #expect(!exact.values.contains { $0.trimmingCharacters(in: .whitespaces).isEmpty })
            #expect(!patterns.values.contains { $0.trimmingCharacters(in: .whitespaces).isEmpty })
        }
        #expect(StudioLocalizationCatalog.exactTranslations.count == refKeys.count)
        #expect(StudioLocalizationCatalog.exactTable(for: .en) == nil && StudioLocalizationCatalog.exactTable(for: .zhHans) == nil)
        #expect(StudioLocalizationCatalog.translate("Raw English", to: .en) == "Raw English")
        #expect(StudioLocalizationCatalog.translate("Unmatched runtime message", to: .ja) == "Unmatched runtime message")
        #expect(StudioLocalizationCatalog.translate("Update 1.2.3 Available", to: .es) != "Update 1.2.3 Available")
        #expect(AppLanguageMode.system.displayName(in: .en) == "Follow System" && AppLanguageMode.system.displayName(in: .zhHans) == "跟随系统" && AppLanguageMode.es.displayName(in: .es) == "Español")
        #expect(ResolvedStudioLanguage.zhHans.isChinese && ResolvedStudioLanguage.zhHant.isChinese && !ResolvedStudioLanguage.en.isChinese)
    }

    @Test
    func interpolatedRuntimeStringsTranslateCleanlyAcrossAllSixLanguages() {
        let samples: [(String, String, [String])] = [
            ("更新至 v0.5.3", "Update v0.5.3", ["v0.5.3"]), ("5 条错误", "5 errors", ["5"]), ("12 秒前", "12s ago", ["12"]),
            ("命中 8 · 未命中 2", "8 hits · 2 misses", ["8", "2"]), ("自愈重试 3 次", "3 retries", ["3"]), ("4 个活跃会话", "4 active sessions", ["4"]),
            ("保留阈值 10%", "10% reserve", ["10"]), ("工具遗忘 2 · 拒答 1", "amnesia 2 · refusal 1", ["2", "1"]),
            ("已归档 5 · 保留 2", "5 archived · 2 retained", ["5", "2"]), ("完成 4 · 进行 1 · 失败 2", "4 ok · 1 active · 2 err", ["4", "1", "2"]),
            ("输入 120 / 输出 45 / 缓存 80", "in 120 / out 45 / cached 80", ["120", "45", "80"]), ("输入 120 / 输出 45", "in 120 / out 45", ["120", "45"]),
            ("网关连通正常 · 15ms · 4 个模型就绪 (v0.1.27)", "Gateway OK · 15ms · 4 models ready (v0.1.27)", ["15", "4", "v0.1.27"]),
            ("已在 3 个已检测 MCP 客户端中注册 2 个", "Registered in 2 of 3 detected MCP client(s)", ["2", "3"]),
            ("上游风控保护暂停中（剩余 45 秒），网关将自动恢复。", "Upstream abuse guard paused (45s remaining) — gateway will resume automatically.", ["45"]),
            ("上游连续拦截 2 次，网关正在自动保护。", "Upstream block streak (2) — gateway protection active.", ["2"]),
            ("第 2 步 / 共 2 步：已进入完全磁盘访问权限 — 将下方 Gemini Web Studio.app 向上拖入列表并确认", "Step 2 of 2: Inside Full Disk Access — drag Gemini Web Studio.app straight up into the list", ["Gemini Web Studio.app"]),
            ("证书：Local Cert。后续热更新将自动复用该身份，macOS 会永久保留辅助功能与完全磁盘访问权限。", "Certificate: Local Cert. Future hot updates re-sign with this identity so macOS preserves permissions.", ["Local Cert"]),
        ]
        for (zh, en, tokens) in samples {
            for lang in Self.addedLangs {
                let tr = lang.text(zh: zh, en: en)
                #expect(tr != en && !tr.contains("$1") && !tr.contains("$2"))
                for tok in tokens { #expect(tr.contains(tok), "Expected \(tok) in \(lang.rawValue): \(tr)") }
            }
        }
    }

    @Test
    func everyStaticAndInterpolatedTextCallAcrossSourcesHasFullCoverage() throws {
        let enumerator = try #require(FileManager.default.enumerator(at: sourcesDirectory(), includingPropertiesForKeys: nil))
        let callRegex = try NSRegularExpression(pattern: #"\.text\(\s*zh:\s*"((?:[^"\\]|\\.|\\\((?:[^()]|\((?:[^()]|\([^)]*\))*\))*\))*)"\s*,\s*en:\s*"((?:[^"\\]|\\.|\\\((?:[^()]|\((?:[^()]|\([^)]*\))*\))*\))*)"\s*\)"#, options: [.dotMatchesLineSeparators])
        let interpRegex = try NSRegularExpression(pattern: #"\\\((?:[^()]|\((?:[^()]|\([^)]*\))*\))*\)"#)

        var staticKeys = Set<String>(), interpolated = Set<String>()
        while let item = enumerator.nextObject() as? URL {
            guard item.pathExtension == "swift" else { continue }
            let content = try String(contentsOf: item, encoding: .utf8)
            for m in callRegex.matches(in: content, range: NSRange(content.startIndex..., in: content)) {
                guard let zhR = Range(m.range(at: 1), in: content), let enR = Range(m.range(at: 2), in: content) else { continue }
                let zhRaw = String(content[zhR]), enRaw = String(content[enR])
                let unescaped = enRaw.replacingOccurrences(of: #"\""#, with: "\"").replacingOccurrences(of: #"\\\\"#, with: "\\")
                if zhRaw.contains(#"\("#) || enRaw.contains(#"\("#) { interpolated.insert(unescaped) } else { staticKeys.insert(unescaped) }
            }
        }
        #expect(staticKeys.count >= 250 && interpolated.count >= 40)

        var missing: [String] = []
        for key in staticKeys.sorted() {
            guard let entry = StudioLocalizationCatalog.exactTranslations[key] else { missing.append("key: \(key)"); continue }
            for lang in Self.addedLangs where (entry.value(for: lang)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "").isEmpty {
                missing.append("empty \(lang.rawValue): \(key)")
            }
        }
        let compiled = try StudioLocalizationCatalog.patternRegexes.map { ($0, try NSRegularExpression(pattern: $0)) }
        for tmpl in interpolated.sorted() {
            let r = NSRange(tmpl.startIndex..., in: tmpl)
            let sNum = interpRegex.stringByReplacingMatches(in: tmpl, range: r, withTemplate: "42")
            let sStr = interpRegex.stringByReplacingMatches(in: tmpl, range: r, withTemplate: "sample")
            guard compiled.contains(where: { _, rx in
                rx.firstMatch(in: sNum, range: NSRange(sNum.startIndex..., in: sNum)) != nil
                    || rx.firstMatch(in: sStr, range: NSRange(sStr.startIndex..., in: sStr)) != nil
            }) else { missing.append("pattern: \(tmpl)"); continue }
            for lang in Self.addedLangs {
                let tr = StudioLocalizationCatalog.translate(sNum, to: lang)
                if tr.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || tr == sNum || tr.contains("$1") || tr.contains("$2") || tr.contains("$3") {
                    missing.append("interp \(lang.rawValue): \(sNum) -> \(tr)")
                }
            }
        }
        #expect(missing.isEmpty, "Localization gaps: \(missing)")
    }
}
