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
        #expect(updated.contains("[profiles.gemini-web]"))
        #expect(updated.contains(#"model = "gemini-4-helium""#))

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
    func detectAllUsesCurrentAIIDEsWithoutObsoleteCursor() throws {
        let home = try makeTempHome()
        defer { try? FileManager.default.removeItem(at: home) }

        let svc = ClientConnectService(homeDirectory: home)
        let clients = svc.detectAll(baseURL: "http://127.0.0.1:18090", selectedModel: "gemini-4-neon")
        let ideGuide = try #require(clients.first(where: { $0.id == .aiIDEs }))
        #expect(ideGuide.name.contains("Grok Build"))
        #expect(ideGuide.name.contains("Zed"))
        #expect(ideGuide.name.contains("Devin Desktop"))
        #expect(ideGuide.snippet.contains("http://127.0.0.1:18090/v1"))
        #expect(clients.allSatisfy { !$0.name.localizedCaseInsensitiveContains("cursor") })
    }
}
