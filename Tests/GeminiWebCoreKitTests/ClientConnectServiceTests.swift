import Foundation
import Testing
@testable import GeminiWebCoreKit

struct ClientConnectServiceTests {
    @Test
    func codexConfigureCustomHomeBackupAuthHeaderAndInvalidUTF8() throws {
        let home = try TestHelpers.makeTempDir("connect-codex")
        defer { try? FileManager.default.removeItem(at: home) }

        // Default home + quoted section replacement + backup + remove
        let codexDir = home.appendingPathComponent(".codex", isDirectory: true)
        try FileManager.default.createDirectory(at: codexDir, withIntermediateDirectories: true)
        let cfgURL = codexDir.appendingPathComponent("config.toml")
        try "[\"desktop\"]\ntheme = \"dark\"\n\n[\"model_providers\".gemini-web]\nbase_url = \"http://127.0.0.1:18090\"\nwire_api = \"responses\"\n\n[projects.\"/tmp/demo\"]\ntrust_level = \"trusted\"\n\n[[skills.config]]\nenabled = true\n".write(to: cfgURL, atomically: true, encoding: .utf8)

        let svc = ClientConnectService(homeDirectory: home)
        let before = try #require(svc.detectAll(baseURL: "http://127.0.0.1:18090").first(where: { $0.id == .codex }))
        #expect(before.isConfigured && before.matchesCurrentGateway)

        _ = try svc.configure(client: .codex, baseURL: "http://127.0.0.1:18090/", apiKey: "gw-secret", selectedModel: "gemini-4-helium")
        let updated = try String(contentsOf: cfgURL, encoding: .utf8)
        #expect(FileManager.default.fileExists(atPath: cfgURL.appendingPathExtension("bak").path))
        #expect(updated.contains("[\"desktop\"]") && updated.contains("[[skills.config]]") && updated.contains("[model_providers.gemini-web]"))
        #expect(updated.contains(#"base_url = "http://127.0.0.1:18090/v1""#) && updated.contains(#"http_headers = { "Authorization" = "Bearer gw-secret" }"#))
        #expect(try String(contentsOf: svc.codexStandaloneConfigURL(), encoding: .utf8).contains("gemini-4-helium"))
        #expect(try String(contentsOf: svc.codexModelCatalogURL(), encoding: .utf8).contains("gemini-4-helium"))

        _ = try svc.remove(client: .codex)
        let removed = try String(contentsOf: cfgURL, encoding: .utf8)
        #expect(!removed.contains("[model_providers.gemini-web]") && removed.contains("[\"desktop\"]"))

        // Invalid UTF-8 rejected
        try Data([0xFF, 0xFE, 0x00]).write(to: cfgURL)
        #expect(throws: ClientConnectError.self) { _ = try svc.configure(client: .codex, baseURL: "http://127.0.0.1:18090") }

        // CODEX_HOME override
        let altHome = home.appendingPathComponent("custom-codex")
        let altSvc = ClientConnectService(homeDirectory: home, environment: ["CODEX_HOME": altHome.path])
        _ = try altSvc.configure(client: .codex, baseURL: "http://127.0.0.1:18090")
        #expect(FileManager.default.fileExists(atPath: altHome.appendingPathComponent("config.toml").path))
    }

    @Test
    func claudeCodeConfigurePreservesKeysAndLoopbackRemoveGuard() throws {
        let home = try TestHelpers.makeTempDir("connect-claude")
        defer { try? FileManager.default.removeItem(at: home) }
        let url = home.appendingPathComponent(".claude/settings.json")
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONSerialization.data(withJSONObject: ["alwaysThinkingEnabled": true, "env": ["CUSTOM_FLAG": "1"]]).write(to: url)

        let svc = ClientConnectService(homeDirectory: home)
        _ = try svc.configure(client: .claudeCode, baseURL: "http://127.0.0.1:18090/v1")
        let env1 = try #require((JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])?["env"] as? [String: Any])
        #expect(env1["CUSTOM_FLAG"] as? String == "1" && env1["ANTHROPIC_BASE_URL"] as? String == "http://127.0.0.1:18090" && env1["ANTHROPIC_API_KEY"] as? String == "local")

        _ = try svc.remove(client: .claudeCode)
        let env2 = try #require((JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])?["env"] as? [String: Any])
        #expect(env2["CUSTOM_FLAG"] as? String == "1" && env2["ANTHROPIC_BASE_URL"] == nil)

        // Third-party proxy preserved unless matching baseURL passed
        try JSONSerialization.data(withJSONObject: ["env": ["ANTHROPIC_BASE_URL": "https://api.example.com", "ANTHROPIC_API_KEY": "sk-remote"]]).write(to: url)
        #expect(svc.detectAll(baseURL: "http://127.0.0.1:18090").first(where: { $0.id == .claudeCode })?.isConfigured == false)
        _ = try svc.remove(client: .claudeCode)
        let envAfterRemove = try (JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])?["env"] as? [String: Any]
        #expect(envAfterRemove?["ANTHROPIC_BASE_URL"] as? String == "https://api.example.com")
        _ = try svc.remove(client: .claudeCode, baseURL: "https://api.example.com")
        let objAfterExplicit = try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any]
        #expect(objAfterExplicit?["env"] == nil)
    }

    @Test
    func openCodeV2V1JSONCAndZedAndGuidedClients() throws {
        let home = try TestHelpers.makeTempDir("connect-json")
        defer { try? FileManager.default.removeItem(at: home) }
        let svc = ClientConnectService(homeDirectory: home, environment: [:])

        // OpenCode v2 fresh write + legacy v1 dual sync + JSONC CRLF + remove
        _ = try svc.configure(client: .openCode, baseURL: "http://127.0.0.1:18090", apiKey: "gw-key")
        let ocURL = try #require(svc.configFileURL(for: .openCode))
        let fresh = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: ocURL)) as? [String: Any])
        #expect(((((fresh["providers"] as? [String: Any])?["gemini-web"] as? [String: Any])?["settings"] as? [String: Any])?["baseURL"] as? String) == "http://127.0.0.1:18090/v1")

        try "{\r\n  // comment\r\n  \"provider\": { \"gemini-web\": { \"options\": { \"baseURL\": \"http://127.0.0.1:18090/v1\", }, }, \"other\": { \"options\": {} }, },\r\n}\r\n".write(to: ocURL, atomically: true, encoding: .utf8)
        #expect(svc.detectAll(baseURL: "http://127.0.0.1:18090").first(where: { $0.id == .openCode })?.matchesCurrentGateway == true)
        _ = try svc.configure(client: .openCode, baseURL: "http://127.0.0.1:18091", apiKey: "gw-2")
        let dual = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: ocURL)) as? [String: Any])
        #expect(((dual["providers"] as? [String: Any])?["gemini-web"]) != nil && ((dual["provider"] as? [String: Any])?["gemini-web"]) != nil)
        _ = try svc.remove(client: .openCode)
        let cleaned = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: ocURL)) as? [String: Any])
        #expect(((cleaned["provider"] as? [String: Any])?["other"]) != nil && ((cleaned["providers"] as? [String: Any])?["gemini-web"]) == nil)

        // Zed JSONC preserve + remove
        let zedURL = try #require(svc.configFileURL(for: .zed))
        try FileManager.default.createDirectory(at: zedURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try "{\n  // theme\n  \"theme\": \"One Dark\",\n  \"language_models\": { \"openai_compatible\": { \"Other\": { \"api_url\": \"https://x/v1\" }, }, },\n}\n".write(to: zedURL, atomically: true, encoding: .utf8)
        _ = try svc.configure(client: .zed, baseURL: "http://127.0.0.1:18090")
        #expect(svc.detectAll(baseURL: "http://127.0.0.1:18090").first(where: { $0.id == .zed })?.matchesCurrentGateway == true)
        _ = try svc.remove(client: .zed)
        let zedAfter = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: zedURL)) as? [String: Any])
        #expect(zedAfter["theme"] as? String == "One Dark" && (((zedAfter["language_models"] as? [String: Any])?["openai_compatible"] as? [String: Any])?["Other"]) != nil)

        // Guided clients + live models summary
        let all = svc.detectAll(baseURL: "http://127.0.0.1:18090")
        for id in [ConnectClientID.hermes, .cursor, .cline, .genericOpenAI] {
            #expect(all.first(where: { $0.id == id })?.snippet.contains("http://127.0.0.1:18090/v1") == true)
        }
        #expect(svc.endpointSummary(baseURL: "http://127.0.0.1:18090", liveModels: ["custom-a"]).models == ["custom-a"])
    }

    @Test
    func tomlSectionAndTopLevelKeyParsers() throws {
        let toml = "# comment\nmodel = \"gemini-4-neon\"\ncustom_flag = true\n\n[projects.\"/repo\"] # keep\ntrust_level = \"trusted\"\n\n[model_providers.gemini-web]\nbase_url = \"http://127.0.0.1:18090/v1\"\ntags = [\n  \"a\",\n  \"b\"\n]\n\n[model_providers.gemini-web.http_headers]\nAuthorization = \"Bearer secret\"\n"
        #expect(!ClientConnectService.matchesTOMLSectionHeader("[projects.\"/repo\"] # keep", table: "model_providers", key: "gemini-web"))
        #expect(ClientConnectService.matchesTOMLSectionHeader("[model_providers.gemini-web.http_headers]", table: "model_providers", key: "gemini-web"))
        #expect(ClientConnectService.extractTOMLSectionBody(from: toml, table: "model_providers", key: "gemini-web")?.contains("18090/v1") == true)

        let stripped = ClientConnectService.removeTOMLSection(from: toml, table: "model_providers", key: "gemini-web")
        #expect(stripped.contains("[projects.\"/repo\"]") && !stripped.contains("[model_providers.gemini-web]"))

        let top = ClientConnectService.extractTopLevelTOMLBody(from: toml)
        #expect(top.contains("custom_flag = true") && !top.contains("[model_providers.gemini-web]"))
        let updated = ClientConnectService.setTopLevelTOMLKey(in: toml, key: "custom_flag", value: "false")
        #expect(updated.contains("custom_flag = false") && updated.contains("[model_providers.gemini-web]"))
        let inserted = ClientConnectService.setTopLevelTOMLKey(in: toml, key: "extra_key", value: "\"ok\"")
        #expect(inserted.contains("extra_key = \"ok\""))
        #expect(!ClientConnectService.removeTOMLKey(in: updated, key: "custom_flag").contains("custom_flag"))
    }
}
