import Foundation
import Testing
@testable import GeminiWebCoreKit

struct ClientConnectServiceTests {
    private func makeTempHome() throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("gemini-studio-connect-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    @Test
    func codexConfigureUpdatesQuotedProviderPreservingOtherSectionsAndCreatesBackup() throws {
        let home = try makeTempHome()
        defer { try? FileManager.default.removeItem(at: home) }

        let codexDir = home.appendingPathComponent(".codex", isDirectory: true)
        try FileManager.default.createDirectory(at: codexDir, withIntermediateDirectories: true)
        let configURL = codexDir.appendingPathComponent("config.toml")
        let initial = """
        ["desktop"]
        theme = "dark"

        ["model_providers".gemini-web]
        base_url = "http://127.0.0.1:18090"
        wire_api = "responses"

        [projects."/tmp/demo"]
        trust_level = "trusted"

        [[skills.config]]
        enabled = true
        """
        try initial.write(to: configURL, atomically: true, encoding: .utf8)

        let svc = ClientConnectService(homeDirectory: home)
        let before = svc.detectAll(baseURL: "http://127.0.0.1:18090", selectedModel: "gemini-4-neon")
        let codexBefore = try #require(before.first(where: { $0.id == .codex }))
        #expect(codexBefore.isConfigured == true)
        #expect(codexBefore.matchesCurrentGateway == true)

        _ = try svc.configure(client: .codex, baseURL: "http://127.0.0.1:18090/", selectedModel: "gemini-4-helium")
        let updated = try String(contentsOf: configURL, encoding: .utf8)

        #expect(FileManager.default.fileExists(atPath: configURL.appendingPathExtension("bak").path))
        #expect(updated.contains(#"["desktop"]"#))
        #expect(updated.contains(#"trust_level = "trusted""#))
        #expect(updated.contains("[[skills.config]]"))
        #expect(!updated.contains(#"["model_providers".gemini-web]"#))
        #expect(updated.contains("[model_providers.gemini-web]"))
        #expect(updated.contains(#"base_url = "http://127.0.0.1:18090/v1""#))
        #expect(updated.contains(#"wire_api = "responses""#))
        #expect(!updated.contains("[profiles.gemini-web]"))
        let standaloneURL = codexDir.appendingPathComponent("gemini-web.config.toml")
        #expect(FileManager.default.fileExists(atPath: standaloneURL.path))
        let standaloneText = try String(contentsOf: standaloneURL, encoding: .utf8)
        #expect(standaloneText.contains(#"model = "gemini-4-helium""#))
        let catalogURL = svc.codexModelCatalogURL()
        #expect(FileManager.default.fileExists(atPath: catalogURL.path))
        let catalogText = try String(contentsOf: catalogURL, encoding: .utf8)
        #expect(catalogText.contains("gemini-4-helium"))

        _ = try svc.remove(client: .codex)
        let removed = try String(contentsOf: configURL, encoding: .utf8)
        #expect(!removed.contains("[model_providers.gemini-web]"))
        #expect(!removed.contains("[profiles.gemini-web]"))
        #expect(removed.contains(#"["desktop"]"#))
        #expect(removed.contains("[[skills.config]]"))
    }

    @Test
    func claudeCodeConfigureMergesEnvPreservingExistingKeysAndRemovesCleanly() throws {
        let home = try makeTempHome()
        defer { try? FileManager.default.removeItem(at: home) }

        let claudeDir = home.appendingPathComponent(".claude", isDirectory: true)
        try FileManager.default.createDirectory(at: claudeDir, withIntermediateDirectories: true)
        let settingsURL = claudeDir.appendingPathComponent("settings.json")
        let initial: [String: Any] = [
            "alwaysThinkingEnabled": true,
            "env": ["CUSTOM_FLAG": "1"],
        ]
        let initData = try JSONSerialization.data(withJSONObject: initial, options: [.prettyPrinted])
        try initData.write(to: settingsURL)

        let svc = ClientConnectService(homeDirectory: home)
        _ = try svc.configure(client: .claudeCode, baseURL: "http://127.0.0.1:18090/v1", apiKey: "", selectedModel: "gemini-4-neon")

        let afterData = try Data(contentsOf: settingsURL)
        let afterObj = try #require(JSONSerialization.jsonObject(with: afterData) as? [String: Any])
        let env = try #require(afterObj["env"] as? [String: Any])
        #expect(afterObj["alwaysThinkingEnabled"] as? Bool == true)
        #expect(env["CUSTOM_FLAG"] as? String == "1")
        #expect(env["ANTHROPIC_BASE_URL"] as? String == "http://127.0.0.1:18090")
        #expect(env["ANTHROPIC_API_KEY"] as? String == "local")

        let detected = svc.detectAll(baseURL: "http://127.0.0.1:18090")
        let claudeStatus = try #require(detected.first(where: { $0.id == .claudeCode }))
        #expect(claudeStatus.isConfigured == true)
        #expect(claudeStatus.matchesCurrentGateway == true)

        _ = try svc.remove(client: .claudeCode)
        let removedData = try Data(contentsOf: settingsURL)
        let removedObj = try #require(JSONSerialization.jsonObject(with: removedData) as? [String: Any])
        let removedEnv = try #require(removedObj["env"] as? [String: Any])
        #expect(removedEnv["CUSTOM_FLAG"] as? String == "1")
        #expect(removedEnv["ANTHROPIC_BASE_URL"] == nil)
        #expect(removedEnv["ANTHROPIC_API_KEY"] == nil)
    }

    @Test
    func openCodeConfigureCreatesAndRemovesProviderCleanly() throws {
        let home = try makeTempHome()
        defer { try? FileManager.default.removeItem(at: home) }

        let svc = ClientConnectService(homeDirectory: home)
        _ = try svc.configure(client: .openCode, baseURL: "http://127.0.0.1:18090", apiKey: "secret-local", selectedModel: "gemini-4-carbon")

        let detected = svc.detectAll(baseURL: "http://127.0.0.1:18090")
        let status = try #require(detected.first(where: { $0.id == .openCode }))
        #expect(status.isConfigured == true)
        #expect(status.matchesCurrentGateway == true)

        _ = try svc.remove(client: .openCode)
        let after = svc.detectAll(baseURL: "http://127.0.0.1:18090")
        let statusAfter = try #require(after.first(where: { $0.id == .openCode }))
        #expect(statusAfter.isConfigured == false)
    }

    @Test
    func detectAllIncludesMainstreamGuidedClientsAndZed() throws {
        let home = try makeTempHome()
        defer { try? FileManager.default.removeItem(at: home) }

        let svc = ClientConnectService(homeDirectory: home, environment: [:])
        let clients = svc.detectAll(baseURL: "http://127.0.0.1:18090", selectedModel: "gemini-4-neon")
        let hermesGuide = try #require(clients.first(where: { $0.id == .hermes }))
        #expect(hermesGuide.name == "Hermes Agent")
        #expect(hermesGuide.snippet.contains("http://127.0.0.1:18090/v1"))
        #expect(hermesGuide.snippet.contains("hermes chat"))
        let cursorGuide = try #require(clients.first(where: { $0.id == .cursor }))
        #expect(cursorGuide.name == "Cursor")
        #expect(cursorGuide.snippet.contains("http://127.0.0.1:18090/v1"))
        let clineGuide = try #require(clients.first(where: { $0.id == .cline }))
        #expect(clineGuide.name.contains("Cline"))
        #expect(clineGuide.snippet.contains("http://127.0.0.1:18090/v1"))
        let genericGuide = try #require(clients.first(where: { $0.id == .genericOpenAI }))
        #expect(genericGuide.snippet.contains("http://127.0.0.1:18090/v1"))
        #expect(clients.allSatisfy { !$0.name.localizedCaseInsensitiveContains("grok build") })
        let zed = try #require(clients.first(where: { $0.id == .zed }))
        #expect(zed.supportsOneClick == true)
    }

    @Test
    func codexRespectsCodexHomeEnvOverride() throws {
        let home = try makeTempHome()
        defer { try? FileManager.default.removeItem(at: home) }

        let customCodexHome = home.appendingPathComponent("custom-codex-home", isDirectory: true)
        let svc = ClientConnectService(homeDirectory: home, environment: ["CODEX_HOME": customCodexHome.path])

        #expect(svc.configFileURL(for: .codex)?.path == customCodexHome.appendingPathComponent("config.toml").path)
        #expect(svc.codexModelCatalogURL().path == customCodexHome.appendingPathComponent("gemini-web-models.json").path)

        _ = try svc.configure(client: .codex, baseURL: "http://127.0.0.1:18090", selectedModel: "gemini-4-neon")
        #expect(FileManager.default.fileExists(atPath: customCodexHome.appendingPathComponent("config.toml").path))
        #expect(!FileManager.default.fileExists(atPath: home.appendingPathComponent(".codex/config.toml").path))
    }

    @Test
    func openCodeWritesV2ProvidersSchemaAndDualHandlesLegacyV1() throws {
        let home = try makeTempHome()
        defer { try? FileManager.default.removeItem(at: home) }

        let opencodeDir = home.appendingPathComponent(".config/opencode", isDirectory: true)
        try FileManager.default.createDirectory(at: opencodeDir, withIntermediateDirectories: true)
        let configURL = opencodeDir.appendingPathComponent("opencode.json")

        // 1. Fresh configure writes OpenCode 2 ("providers" + "settings" + "limit")
        let svc = ClientConnectService(homeDirectory: home, environment: [:])
        _ = try svc.configure(client: .openCode, baseURL: "http://127.0.0.1:18090", apiKey: "gw-key", selectedModel: "gemini-4-neon")
        let freshObj = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: configURL)) as? [String: Any])
        let providersV2 = try #require(freshObj["providers"] as? [String: Any])
        let geminiV2 = try #require(providersV2["gemini-web"] as? [String: Any])
        let settingsV2 = try #require(geminiV2["settings"] as? [String: Any])
        #expect(settingsV2["baseURL"] as? String == "http://127.0.0.1:18090/v1")
        let modelsV2 = try #require(geminiV2["models"] as? [String: Any])
        let neonV2 = try #require(modelsV2["gemini-4-neon"] as? [String: Any])
        let limitV2 = try #require(neonV2["limit"] as? [String: Any])
        #expect(limitV2["context"] as? Int == 1_048_576)

        // 2. Legacy v1-only config is detected and dual-synced on configure, then cleaned from both on remove
        let legacyV1 = """
        {
          "provider": {
            "gemini-web": {
              "npm": "@ai-sdk/openai-compatible",
              "options": { "baseURL": "http://127.0.0.1:18090/v1", "apiKey": "local" }
            },
            "other": { "options": { "baseURL": "https://other.example/v1" } }
          }
        }
        """
        try legacyV1.write(to: configURL, atomically: true, encoding: .utf8)
        let legacyDetected = try #require(svc.detectAll(baseURL: "http://127.0.0.1:18090").first(where: { $0.id == .openCode }))
        #expect(legacyDetected.isConfigured == true)
        #expect(legacyDetected.matchesCurrentGateway == true)

        _ = try svc.configure(client: .openCode, baseURL: "http://127.0.0.1:18091", apiKey: "gw-2", selectedModel: "gemini-4-neon")
        let dualObj = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: configURL)) as? [String: Any])
        #expect(((dualObj["providers"] as? [String: Any])?["gemini-web"]) != nil)
        #expect(((dualObj["provider"] as? [String: Any])?["gemini-web"]) != nil)

        _ = try svc.remove(client: .openCode)
        let cleanedObj = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: configURL)) as? [String: Any])
        #expect(((cleanedObj["providers"] as? [String: Any])?["gemini-web"]) == nil)
        #expect(((cleanedObj["provider"] as? [String: Any])?["gemini-web"]) == nil)
        #expect(((cleanedObj["provider"] as? [String: Any])?["other"]) != nil)
    }

    @Test
    func zedConfigurePreservesJSONCSettingsAndRemovesCleanly() throws {
        let home = try makeTempHome()
        defer { try? FileManager.default.removeItem(at: home) }

        let zedDir = home.appendingPathComponent(".config/zed", isDirectory: true)
        try FileManager.default.createDirectory(at: zedDir, withIntermediateDirectories: true)
        let settingsURL = zedDir.appendingPathComponent("settings.json")
        let initial = """
        {
          // Zed user theme
          "theme": "One Dark",
          "language_models": {
            "openai_compatible": {
              "OtherProvider": { "api_url": "https://other.example/v1" },
            },
          },
        }
        """
        try initial.write(to: settingsURL, atomically: true, encoding: .utf8)

        let svc = ClientConnectService(homeDirectory: home)
        _ = try svc.configure(client: .zed, baseURL: "http://127.0.0.1:18090", selectedModel: "gemini-4-neon")
        #expect(FileManager.default.fileExists(atPath: settingsURL.appendingPathExtension("bak").path))

        let detected = svc.detectAll(baseURL: "http://127.0.0.1:18090")
        let zedStatus = try #require(detected.first(where: { $0.id == .zed }))
        #expect(zedStatus.isConfigured == true)
        #expect(zedStatus.matchesCurrentGateway == true)

        _ = try svc.remove(client: .zed)
        let afterData = try Data(contentsOf: settingsURL)
        let afterObj = try #require(JSONSerialization.jsonObject(with: afterData) as? [String: Any])
        #expect(afterObj["theme"] as? String == "One Dark")
        let lms = try #require(afterObj["language_models"] as? [String: Any])
        let compat = try #require(lms["openai_compatible"] as? [String: Any])
        #expect(compat["OtherProvider"] != nil)
        #expect(compat["Gemini Web Studio"] == nil)
    }

    @Test
    func tomlSectionParserHandlesTrailingCommentsMultilineArraysAndSubtables() throws {
        let toml = """
        [projects."/repo"] # keep this section
        trust_level = "trusted"

        [model_providers.gemini-web]
        base_url = "http://127.0.0.1:18090/v1"
        wire_api = "responses"
        tags = [
          "a",
          "b"
        ]

        [model_providers.gemini-web.http_headers]
        Authorization = "Bearer secret"

        [profiles.gemini-web]
        model = "gemini-4-neon"
        """

        #expect(ClientConnectService.matchesTOMLSectionHeader(#"[projects."/repo"] # keep this section"#, table: "model_providers", key: "gemini-web") == false)
        #expect(ClientConnectService.matchesTOMLSectionHeader("[model_providers.gemini-web.http_headers]", table: "model_providers", key: "gemini-web") == true)

        let body = try #require(ClientConnectService.extractTOMLSectionBody(from: toml, table: "model_providers", key: "gemini-web"))
        #expect(body.contains(#"base_url = "http://127.0.0.1:18090/v1""#))

        let removed = ClientConnectService.removeTOMLSection(from: toml, table: "model_providers", key: "gemini-web")
        #expect(removed.contains(#"[projects."/repo"]"#))
        #expect(!removed.contains("[model_providers.gemini-web]"))
        #expect(!removed.contains("[model_providers.gemini-web.http_headers]"))
    }

    @Test
    func codexRejectsInvalidUTF8AndEmitsAuthHeaderForNonLocalKey() throws {
        let home = try makeTempHome()
        defer { try? FileManager.default.removeItem(at: home) }

        let codexDir = home.appendingPathComponent(".codex", isDirectory: true)
        try FileManager.default.createDirectory(at: codexDir, withIntermediateDirectories: true)
        let configURL = codexDir.appendingPathComponent("config.toml")
        try Data([0xFF, 0xFE, 0x00]).write(to: configURL)

        let svc = ClientConnectService(homeDirectory: home)
        #expect(throws: ClientConnectError.self) {
            _ = try svc.configure(client: .codex, baseURL: "http://127.0.0.1:18090", apiKey: "gw-secret", selectedModel: "gemini-4-neon")
        }

        let validURL = codexDir.appendingPathComponent("config.toml")
        try "".write(to: validURL, atomically: true, encoding: .utf8)
        _ = try svc.configure(client: .codex, baseURL: "http://127.0.0.1:18090", apiKey: "gw-secret", selectedModel: "gemini-4-neon")
        let content = try String(contentsOf: validURL, encoding: .utf8)
        #expect(content.contains(#"http_headers = { "Authorization" = "Bearer gw-secret" }"#))
    }

    @Test
    func claudeCodeLoopbackGuardPreservesThirdPartyProxyOnRemove() throws {
        let home = try makeTempHome()
        defer { try? FileManager.default.removeItem(at: home) }

        let claudeDir = home.appendingPathComponent(".claude", isDirectory: true)
        try FileManager.default.createDirectory(at: claudeDir, withIntermediateDirectories: true)
        let settingsURL = claudeDir.appendingPathComponent("settings.json")
        let remoteObj: [String: Any] = [
            "env": [
                "ANTHROPIC_BASE_URL": "https://api.example.com",
                "ANTHROPIC_API_KEY": "sk-remote-secret",
            ],
        ]
        try JSONSerialization.data(withJSONObject: remoteObj).write(to: settingsURL)

        let svc = ClientConnectService(homeDirectory: home)
        let detectedRemote = svc.detectAll(baseURL: "http://127.0.0.1:18090")
        let claudeRemote = try #require(detectedRemote.first(where: { $0.id == .claudeCode }))
        #expect(claudeRemote.isConfigured == false)

        _ = try svc.remove(client: .claudeCode)

        let afterData = try Data(contentsOf: settingsURL)
        let afterObj = try #require(JSONSerialization.jsonObject(with: afterData) as? [String: Any])
        let env = try #require(afterObj["env"] as? [String: Any])
        #expect(env["ANTHROPIC_BASE_URL"] as? String == "https://api.example.com")
        #expect(env["ANTHROPIC_API_KEY"] as? String == "sk-remote-secret")

        // When Studio explicitly matches a custom non-loopback gatewayBaseURL, removal succeeds cleanly.
        _ = try svc.remove(client: .claudeCode, baseURL: "https://api.example.com")
        let afterExplicitData = try Data(contentsOf: settingsURL)
        let afterExplicitObj = try #require(JSONSerialization.jsonObject(with: afterExplicitData) as? [String: Any])
        #expect(afterExplicitObj["env"] == nil)
    }

    @Test
    func openCodeParsesJSONCAndEndpointSummaryUsesLiveModels() throws {
        let home = try makeTempHome()
        defer { try? FileManager.default.removeItem(at: home) }

        let opencodeDir = home.appendingPathComponent(".config/opencode", isDirectory: true)
        try FileManager.default.createDirectory(at: opencodeDir, withIntermediateDirectories: true)
        let opencodeURL = opencodeDir.appendingPathComponent("opencode.json")
        let jsonc = """
        {
          // comment
          "provider": {
            "gemini-web": {
              "options": {
                "baseURL": "http://127.0.0.1:18090/v1",
              },
            },
          },
        }
        """
        try jsonc.write(to: opencodeURL, atomically: true, encoding: .utf8)

        let svc = ClientConnectService(homeDirectory: home)
        let detected = svc.detectAll(baseURL: "http://127.0.0.1:18090")
        let status = try #require(detected.first(where: { $0.id == .openCode }))
        #expect(status.isConfigured == true)
        #expect(status.matchesCurrentGateway == true)

        let summary = svc.endpointSummary(baseURL: "http://127.0.0.1:18090", liveModels: ["custom-model-a"])
        #expect(summary.models == ["custom-model-a"])

        // CRLF line endings must terminate `//` JSONC comments cleanly (Swift treats `\r\n` as one Character).
        let crlfJSONC = "{\r\n  // crlf comment\r\n  \"provider\": {\r\n    \"gemini-web\": {\r\n      \"options\": {\r\n        \"baseURL\": \"http://127.0.0.1:18090/v1\",\r\n      },\r\n    },\r\n  },\r\n}\r\n"
        try crlfJSONC.write(to: opencodeURL, atomically: true, encoding: .utf8)
        let detectedCRLF = svc.detectAll(baseURL: "http://127.0.0.1:18090")
        let statusCRLF = try #require(detectedCRLF.first(where: { $0.id == .openCode }))
        #expect(statusCRLF.isConfigured == true)
        #expect(statusCRLF.matchesCurrentGateway == true)
    }
}

    @Test
    func topLevelTOMLHelpersExtractSetAndRemoveKeysWithoutTouchingTables() {
        let toml = """
        # top comment
        model = "gemini-4-neon"
        custom_flag = true

        [model_providers.gemini-web]
        base_url = "httphttp://127.0.0.1:18090/v1"
        """

        let topBody = ClientConnectService.extractTopLevelTOMLBody(from: toml)
        #expect(topBody.contains(#"model = "gemini-4-neon""#))
        #expect(topBody.contains("custom_flag = true"))
        #expect(!topBody.contains("[model_providers.gemini-web]"))

        let updated = ClientConnectService.setTopLevelTOMLKey(in: toml, key: "custom_flag", value: "false")
        #expect(updated.contains("custom_flag = false"))
        #expect(updated.contains("[model_providers.gemini-web]"))

        let inserted = ClientConnectService.setTopLevelTOMLKey(in: toml, key: "extra_key", value: "\"ok\"")
        #expect(inserted.contains("extra_key = \"ok\""))
        #expect(inserted.contains("[model_providers.gemini-web]"))

        let removed = ClientConnectService.removeTOMLKey(in: updated, key: "custom_flag")
        #expect(!removed.contains("custom_flag"))
        #expect(removed.contains("[model_providers.gemini-web]"))
    }
