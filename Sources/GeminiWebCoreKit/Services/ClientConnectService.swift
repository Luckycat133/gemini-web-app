import Foundation

public enum ClientConnectError: LocalizedError, Sendable {
    case unsupportedOneClick(ConnectClientID)
    case invalidJSON(String)
    case fileOperationFailed(String)

    public var errorDescription: String? {
        switch self {
        case .unsupportedOneClick(let client):
            return "\(client.displayName) uses manual GUI setup; copy the fields or snippet directly."
        case .invalidJSON(let path):
            return "Existing config file is not a valid JSON object: \(path)"
        case .fileOperationFailed(let reason):
            return reason
        }
    }
}

/// Detects, generates copy-ready snippets for, and safely auto-configures external AI clients
/// (Codex, Claude Code, OpenCode, Grok Build / Zed / Devin Desktop, and generic OpenAI/Responses/Anthropic apps).
public struct ClientConnectService: Sendable {
    public static let defaultModels: [String] = [
        "gemini-4-auto",
        "gemini-4-helium",
        "gemini-4-neon",
        "gemini-4-carbon",
    ]

    public let homeDirectory: URL

    public init(homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser) {
        self.homeDirectory = homeDirectory
    }

    public func normalizedBaseURL(_ raw: String) -> String {
        var trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        while trimmed.hasSuffix("/") {
            trimmed.removeLast()
        }
        if trimmed.lowercased().hasSuffix("/v1") {
            trimmed = String(trimmed.dropLast(3))
        }
        return trimmed.isEmpty ? "http://127.0.0.1:18090" : trimmed
    }

    public func effectiveAPIKey(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "local" : trimmed
    }

    public func endpointSummary(
        baseURL: String,
        apiKey: String = "",
        liveModels: [String] = []
    ) -> GatewayEndpointSummary {
        let root = normalizedBaseURL(baseURL)
        let key = effectiveAPIKey(apiKey)
        let models = liveModels.isEmpty ? Self.defaultModels : liveModels
        return GatewayEndpointSummary(
            baseURL: root,
            openAIBaseURL: "\(root)/v1",
            anthropicBaseURL: root,
            responsesURL: "\(root)/v1/responses",
            chatCompletionsURL: "\(root)/v1/chat/completions",
            messagesURL: "\(root)/v1/messages",
            apiKeyPlaceholder: key,
            models: models
        )
    }

    public func configFileURL(for client: ConnectClientID) -> URL? {
        switch client {
        case .codex:
            return homeDirectory.appendingPathComponent(".codex/config.toml")
        case .claudeCode:
            return homeDirectory.appendingPathComponent(".claude/settings.json")
        case .openCode:
            return homeDirectory.appendingPathComponent(".config/opencode/opencode.json")
        case .aiIDEs, .genericOpenAI:
            return nil
        }
    }

    public func detectAll(
        baseURL: String,
        apiKey: String = "",
        selectedModel: String = "gemini-4-neon"
    ) -> [ConnectClientStatus] {
        let root = normalizedBaseURL(baseURL)
        let key = effectiveAPIKey(apiKey)
        let model = selectedModel.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? "gemini-4-neon"
            : selectedModel.trimmingCharacters(in: .whitespacesAndNewlines)

        return [
            detectCodex(root: root, model: model),
            detectClaudeCode(root: root, key: key, model: model),
            detectOpenCode(root: root, key: key, model: model),
            aiIDEsGuide(root: root, key: key, model: model),
            genericOpenAIGuide(root: root, key: key, model: model),
        ]
    }

    public func curlResponsesTestCommand(
        baseURL: String,
        apiKey: String = "",
        model: String = "gemini-4-helium"
    ) -> String {
        let root = normalizedBaseURL(baseURL)
        let key = effectiveAPIKey(apiKey)
        return """
        curl -s \(root)/v1/responses \\
          -H "Authorization: Bearer \(key)" \\
          -H "Content-Type: application/json" \\
          -d '{"model":"\(model)","input":"Reply with OK"}'
        """
    }

    public func configure(
        client: ConnectClientID,
        baseURL: String,
        apiKey: String = "",
        selectedModel: String = "gemini-4-neon"
    ) throws -> String {
        let root = normalizedBaseURL(baseURL)
        let key = effectiveAPIKey(apiKey)
        let model = selectedModel.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? "gemini-4-neon"
            : selectedModel.trimmingCharacters(in: .whitespacesAndNewlines)

        switch client {
        case .codex:
            return try configureCodex(root: root, model: model)
        case .claudeCode:
            return try configureClaudeCode(root: root, key: key)
        case .openCode:
            return try configureOpenCode(root: root, key: key)
        case .aiIDEs, .genericOpenAI:
            throw ClientConnectError.unsupportedOneClick(client)
        }
    }

    public func remove(client: ConnectClientID) throws -> String {
        switch client {
        case .codex:
            return try removeCodex()
        case .claudeCode:
            return try removeClaudeCode()
        case .openCode:
            return try removeOpenCode()
        case .aiIDEs, .genericOpenAI:
            throw ClientConnectError.unsupportedOneClick(client)
        }
    }

    // MARK: - Codex (~/.codex/config.toml)

    private func codexSnippet(root: String, model: String) -> String {
        """
        [model_providers.gemini-web]
        name = "Gemini Web Studio"
        base_url = "\(root)/v1"
        wire_api = "responses"
        requires_openai_auth = false

        [profiles.gemini-web]
        model_provider = "gemini-web"
        model = "\(model)"
        """
    }

    private func detectCodex(root: String, model: String) -> ConnectClientStatus {
        let url = configFileURL(for: .codex)!
        let exists = FileManager.default.fileExists(atPath: url.path)
        var configured = false
        var matchesGateway = false

        if exists, let text = try? String(contentsOf: url, encoding: .utf8) {
            if let body = Self.extractTOMLSectionBody(from: text, table: "model_providers", key: "gemini-web") {
                configured = true
                let expectedV1 = "\(root)/v1"
                let hasURL = body.contains("\"\(expectedV1)\"") || body.contains("\"\(root)\"")
                let hasResponses = body.contains("\"responses\"") || body.contains("\"chat\"")
                matchesGateway = hasURL && hasResponses
            }
        }

        return ConnectClientStatus(
            id: .codex,
            name: "Codex",
            configPath: url.path,
            supportsOneClick: true,
            configFileExists: exists,
            isConfigured: configured,
            matchesCurrentGateway: matchesGateway,
            launchCommand: "codex -p gemini-web",
            snippet: codexSnippet(root: root, model: model),
            snippetTitle: "~/.codex/config.toml"
        )
    }

    private func configureCodex(root: String, model: String) throws -> String {
        let url = configFileURL(for: .codex)!
        try ensureParentDir(for: url)

        let existing = (try? String(contentsOf: url, encoding: .utf8)) ?? ""
        if FileManager.default.fileExists(atPath: url.path) {
            try createBackupOnce(for: url)
        }

        var updated = Self.removeTOMLSection(from: existing, table: "model_providers", key: "gemini-web")
        updated = Self.removeTOMLSection(from: updated, table: "profiles", key: "gemini-web")
        updated = updated.trimmingCharacters(in: .newlines)

        let block = codexSnippet(root: root, model: model)
        let finalContent = updated.isEmpty ? "\(block)\n" : "\(updated)\n\n\(block)\n"
        try writeAtomically(finalContent, to: url)
        return "Configured Codex provider & profile in \(url.path) (run: codex -p gemini-web)."
    }

    private func removeCodex() throws -> String {
        let url = configFileURL(for: .codex)!
        guard FileManager.default.fileExists(atPath: url.path),
              let existing = try? String(contentsOf: url, encoding: .utf8)
        else {
            return "No Codex config found at \(url.path)."
        }

        let hadProvider = Self.extractTOMLSectionBody(from: existing, table: "model_providers", key: "gemini-web") != nil
        let hadProfile = Self.extractTOMLSectionBody(from: existing, table: "profiles", key: "gemini-web") != nil
        guard hadProvider || hadProfile else {
            return "No gemini-web provider found in Codex config."
        }

        try createBackupOnce(for: url)
        var updated = Self.removeTOMLSection(from: existing, table: "model_providers", key: "gemini-web")
        updated = Self.removeTOMLSection(from: updated, table: "profiles", key: "gemini-web")
        let trimmed = updated.trimmingCharacters(in: .newlines)
        let finalContent = trimmed.isEmpty ? "" : "\(trimmed)\n"
        try writeAtomically(finalContent, to: url)
        return "Removed gemini-web provider from Codex config."
    }

    // MARK: - Claude Code (~/.claude/settings.json)

    private func claudeSnippet(root: String, key: String) -> String {
        """
        {
          "env": {
            "ANTHROPIC_BASE_URL": "\(root)",
            "ANTHROPIC_API_KEY": "\(key)"
          }
        }
        """
    }

    private func detectClaudeCode(root: String, key: String, model: String) -> ConnectClientStatus {
        let url = configFileURL(for: .claudeCode)!
        let exists = FileManager.default.fileExists(atPath: url.path)
        var configured = false
        var matchesGateway = false

        if exists,
           let data = try? Data(contentsOf: url),
           let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let env = json["env"] as? [String: Any],
           let configuredURL = env["ANTHROPIC_BASE_URL"] as? String,
           !configuredURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        {
            let normConfigured = normalizedBaseURL(configuredURL)
            if normConfigured == root || configuredURL.contains("127.0.0.1:18090") || configuredURL.contains("localhost:18090") {
                configured = true
                matchesGateway = (normConfigured == root)
            }
        }

        return ConnectClientStatus(
            id: .claudeCode,
            name: "Claude Code",
            configPath: url.path,
            supportsOneClick: true,
            configFileExists: exists,
            isConfigured: configured,
            matchesCurrentGateway: matchesGateway,
            launchCommand: "ANTHROPIC_BASE_URL=\(root) ANTHROPIC_API_KEY=\(key) claude --model \(model)",
            snippet: claudeSnippet(root: root, key: key),
            snippetTitle: "~/.claude/settings.json"
        )
    }

    private func configureClaudeCode(root: String, key: String) throws -> String {
        let url = configFileURL(for: .claudeCode)!
        try ensureParentDir(for: url)

        var rootObj: [String: Any] = [:]
        if FileManager.default.fileExists(atPath: url.path) {
            let data = try Data(contentsOf: url)
            guard let parsed = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                throw ClientConnectError.invalidJSON(url.path)
            }
            rootObj = parsed
            try createBackupOnce(for: url)
        }

        var env = (rootObj["env"] as? [String: Any]) ?? [:]
        env["ANTHROPIC_BASE_URL"] = root
        env["ANTHROPIC_API_KEY"] = key
        rootObj["env"] = env

        try writeJSONAtomically(rootObj, to: url)
        return "Configured Claude Code gateway env in \(url.path)."
    }

    private func removeClaudeCode() throws -> String {
        let url = configFileURL(for: .claudeCode)!
        guard FileManager.default.fileExists(atPath: url.path) else {
            return "No Claude Code settings found at \(url.path)."
        }
        let data = try Data(contentsOf: url)
        guard var rootObj = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw ClientConnectError.invalidJSON(url.path)
        }
        guard var env = rootObj["env"] as? [String: Any],
              env["ANTHROPIC_BASE_URL"] != nil || env["ANTHROPIC_API_KEY"] != nil
        else {
            return "No local gateway env entries found in Claude Code settings."
        }

        try createBackupOnce(for: url)
        env.removeValue(forKey: "ANTHROPIC_BASE_URL")
        env.removeValue(forKey: "ANTHROPIC_API_KEY")
        if env.isEmpty {
            rootObj.removeValue(forKey: "env")
        } else {
            rootObj["env"] = env
        }
        try writeJSONAtomically(rootObj, to: url)
        return "Removed local gateway env from Claude Code settings."
    }

    // MARK: - OpenCode (~/.config/opencode/opencode.json)

    private func openCodeProviderDict(root: String, key: String) -> [String: Any] {
        [
            "npm": "@ai-sdk/openai-compatible",
            "name": "Gemini Web Studio",
            "options": [
                "baseURL": "\(root)/v1",
                "apiKey": key,
            ],
            "models": [
                "gemini-4-auto": ["name": "Gemini 4 Auto"],
                "gemini-4-helium": ["name": "Gemini 4 Helium"],
                "gemini-4-neon": ["name": "Gemini 4 Neon"],
                "gemini-4-carbon": ["name": "Gemini 4 Carbon"],
            ],
        ]
    }

    private func openCodeSnippet(root: String, key: String) -> String {
        """
        {
          "provider": {
            "gemini-web": {
              "npm": "@ai-sdk/openai-compatible",
              "name": "Gemini Web Studio",
              "options": {
                "baseURL": "\(root)/v1",
                "apiKey": "\(key)"
              },
              "models": {
                "gemini-4-auto": { "name": "Gemini 4 Auto" },
                "gemini-4-helium": { "name": "Gemini 4 Helium" },
                "gemini-4-neon": { "name": "Gemini 4 Neon" },
                "gemini-4-carbon": { "name": "Gemini 4 Carbon" }
              }
            }
          }
        }
        """
    }

    private func detectOpenCode(root: String, key: String, model: String) -> ConnectClientStatus {
        let url = configFileURL(for: .openCode)!
        let exists = FileManager.default.fileExists(atPath: url.path)
        var configured = false
        var matchesGateway = false

        if exists,
           let data = try? Data(contentsOf: url),
           let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let providers = json["provider"] as? [String: Any],
           let entry = providers["gemini-web"] as? [String: Any]
        {
            configured = true
            if let options = entry["options"] as? [String: Any],
               let base = options["baseURL"] as? String
            {
                matchesGateway = (normalizedBaseURL(base) == root)
            }
        }

        return ConnectClientStatus(
            id: .openCode,
            name: "OpenCode",
            configPath: url.path,
            supportsOneClick: true,
            configFileExists: exists,
            isConfigured: configured,
            matchesCurrentGateway: matchesGateway,
            launchCommand: "opencode -m gemini-web/\(model)",
            snippet: openCodeSnippet(root: root, key: key),
            snippetTitle: "~/.config/opencode/opencode.json"
        )
    }

    private func configureOpenCode(root: String, key: String) throws -> String {
        let url = configFileURL(for: .openCode)!
        try ensureParentDir(for: url)

        var rootObj: [String: Any] = [:]
        if FileManager.default.fileExists(atPath: url.path) {
            let data = try Data(contentsOf: url)
            guard let parsed = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                throw ClientConnectError.invalidJSON(url.path)
            }
            rootObj = parsed
            try createBackupOnce(for: url)
        }

        var providers = (rootObj["provider"] as? [String: Any]) ?? [:]
        providers["gemini-web"] = openCodeProviderDict(root: root, key: key)
        rootObj["provider"] = providers

        try writeJSONAtomically(rootObj, to: url)
        return "Configured OpenCode provider in \(url.path)."
    }

    private func removeOpenCode() throws -> String {
        let url = configFileURL(for: .openCode)!
        guard FileManager.default.fileExists(atPath: url.path) else {
            return "No OpenCode config found at \(url.path)."
        }
        let data = try Data(contentsOf: url)
        guard var rootObj = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw ClientConnectError.invalidJSON(url.path)
        }
        guard var providers = rootObj["provider"] as? [String: Any],
              providers["gemini-web"] != nil
        else {
            return "No gemini-web provider found in OpenCode config."
        }

        try createBackupOnce(for: url)
        providers.removeValue(forKey: "gemini-web")
        rootObj["provider"] = providers
        try writeJSONAtomically(rootObj, to: url)
        return "Removed gemini-web provider from OpenCode config."
    }

    // MARK: - Guided Manual Apps (AI IDEs & Generic OpenAI/Responses/Anthropic Apps)

    private func aiIDEsGuide(root: String, key: String, model: String) -> ConnectClientStatus {
        let snippet = """
        Base URL (OpenAI / Responses): \(root)/v1
        API Key: \(key)
        Model: \(model)

        Zed (~/.config/zed/settings.json -> language_models.openai_compatible):
        "api_url": "\(root)/v1"
        """
        return ConnectClientStatus(
            id: .aiIDEs,
            name: "Grok Build / Zed / Devin Desktop",
            configPath: nil,
            supportsOneClick: false,
            configFileExists: false,
            isConfigured: false,
            matchesCurrentGateway: false,
            launchCommand: nil,
            snippet: snippet,
            snippetTitle: "AI IDE OpenAI-Compatible Provider Settings"
        )
    }

    private func genericOpenAIGuide(root: String, key: String, model: String) -> ConnectClientStatus {
        let snippet = """
        OpenAI / Responses Base URL: \(root)/v1
        Anthropic Base URL: \(root)
        API Key: \(key)
        Model: \(model)
        Supported Paths: /v1/responses, /responses, /v1/chat/completions, /v1/messages, /v1/models
        """
        return ConnectClientStatus(
            id: .genericOpenAI,
            name: "Cherry Studio / Chatbox / Open WebUI / Any App",
            configPath: nil,
            supportsOneClick: false,
            configFileExists: false,
            isConfigured: false,
            matchesCurrentGateway: false,
            launchCommand: curlResponsesTestCommand(baseURL: root, apiKey: key, model: model),
            snippet: snippet,
            snippetTitle: "Universal OpenAI / Responses / Anthropic Fields"
        )
    }

    // MARK: - TOML Section Helpers (Scoped, Non-Destructive)

    static func matchesTOMLSectionHeader(_ line: String, table: String, key: String) -> Bool {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        guard trimmed.hasPrefix("["), trimmed.hasSuffix("]"), !trimmed.hasPrefix("[[") else {
            return false
        }
        let inner = String(trimmed.dropFirst().dropLast()).trimmingCharacters(in: .whitespaces)
        let parts = inner.split(separator: ".", omittingEmptySubsequences: false).map { part in
            var s = part.trimmingCharacters(in: .whitespaces)
            if (s.hasPrefix("\"") && s.hasSuffix("\"")) || (s.hasPrefix("'") && s.hasSuffix("'")) {
                s = String(s.dropFirst().dropLast())
            }
            return s
        }
        return parts.count == 2 && parts[0] == table && parts[1] == key
    }

    static func isAnyTOMLHeader(_ line: String) -> Bool {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        return trimmed.hasPrefix("[") && trimmed.hasSuffix("]")
    }

    static func extractTOMLSectionBody(from text: String, table: String, key: String) -> String? {
        let lines = text.components(separatedBy: .newlines)
        var inside = false
        var collected: [String] = []
        for line in lines {
            if isAnyTOMLHeader(line) {
                if inside {
                    break
                }
                if matchesTOMLSectionHeader(line, table: table, key: key) {
                    inside = true
                    continue
                }
            } else if inside {
                collected.append(line)
            }
        }
        return inside ? collected.joined(separator: "\n") : nil
    }

    static func removeTOMLSection(from text: String, table: String, key: String) -> String {
        let lines = text.components(separatedBy: .newlines)
        var result: [String] = []
        var skipping = false
        for line in lines {
            if isAnyTOMLHeader(line) {
                if matchesTOMLSectionHeader(line, table: table, key: key) {
                    skipping = true
                    // Drop one preceding blank line to avoid accumulating blank gaps
                    if let last = result.last, last.trimmingCharacters(in: .whitespaces).isEmpty {
                        result.removeLast()
                    }
                    continue
                } else {
                    skipping = false
                }
            }
            if !skipping {
                result.append(line)
            }
        }
        return result.joined(separator: "\n")
    }

    // MARK: - File IO Helpers

    private func ensureParentDir(for url: URL) throws {
        let dir = url.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }

    private func createBackupOnce(for url: URL) throws {
        let backup = url.appendingPathExtension("bak")
        guard !FileManager.default.fileExists(atPath: backup.path) else { return }
        let data = try Data(contentsOf: url)
        try data.write(to: backup, options: [.atomic])
    }

    private func writeAtomically(_ text: String, to url: URL) throws {
        guard let data = text.data(using: .utf8) else {
            throw ClientConnectError.fileOperationFailed("Unable to encode UTF-8 config for \(url.path)")
        }
        try data.write(to: url, options: [.atomic])
    }

    private func writeJSONAtomically(_ object: [String: Any], to url: URL) throws {
        let data = try JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted, .sortedKeys])
        try data.write(to: url, options: [.atomic])
    }
}
