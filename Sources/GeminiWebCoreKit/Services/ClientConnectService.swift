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

/// Detects, generates copy-ready snippets for, and safely auto-configures external AI clients.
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

    private func explicitCustomAPIKey(_ raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed != "local" else { return nil }
        return trimmed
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
        case .zed:
            return homeDirectory.appendingPathComponent(".config/zed/settings.json")
        case .cline, .genericOpenAI:
            return nil
        }
    }

    public func codexModelCatalogURL() -> URL {
        homeDirectory.appendingPathComponent(".codex/gemini-web-models.json")
    }

    public func codexStandaloneConfigURL() -> URL {
        homeDirectory.appendingPathComponent(".codex/gemini-web.config.toml")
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
            detectCodex(root: root, apiKey: apiKey, model: model),
            detectClaudeCode(root: root, key: key, model: model),
            detectOpenCode(root: root, key: key, model: model),
            detectZed(root: root, model: model),
            clineGuide(root: root, key: key, model: model),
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
        let payload = "{\"model\":\"\(Self.escapeJSON(model))\",\"input\":\"Reply with OK\"}"
        return """
        curl -s \(Self.shellQuote("\(root)/v1/responses")) \
          -H \(Self.shellQuote("Authorization: Bearer \(key)")) \
          -H 'Content-Type: application/json' \
          -d \(Self.shellQuote(payload))

        curl -s \(Self.shellQuote("\(root)/v1/chat/completions")) \
          -H \(Self.shellQuote("Authorization: Bearer \(key)")) \
          -H 'Content-Type: application/json' \
          -d \(Self.shellQuote("{\"model\":\"\(Self.escapeJSON(model))\",\"messages\":[{\"role\":\"user\",\"content\":\"Reply with OK\"}]}"))

        curl -s \(Self.shellQuote("\(root)/v1/messages")) \
          -H \(Self.shellQuote("x-api-key: \(key)")) \
          -H 'Content-Type: application/json' \
          -d \(Self.shellQuote("{\"model\":\"\(Self.escapeJSON(model))\",\"max_tokens\":64,\"messages\":[{\"role\":\"user\",\"content\":\"Reply with OK\"}]}"))
        """
    }

    public func remoteSyncBundle(
        targetBaseURL: String,
        apiKey: String = "",
        model: String = "gemini-4-neon"
    ) -> RemoteSyncBundle {
        let root = normalizedBaseURL(targetBaseURL)
        let key = effectiveAPIKey(apiKey)
        let m = model.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "gemini-4-neon" : model
        let shellEnv = """
        export GEMINI_GATEWAY_BASE_URL=\(Self.shellQuote(root))
        export OPENAI_BASE_URL=\(Self.shellQuote("\(root)/v1"))
        export ANTHROPIC_BASE_URL=\(Self.shellQuote(root))
        export ANTHROPIC_API_KEY=\(Self.shellQuote(key))
        """
        return RemoteSyncBundle(
            targetBaseURL: root,
            apiKey: key,
            model: m,
            shellEnvExport: shellEnv,
            codexConfigTOML: codexSnippet(root: root, apiKey: apiKey, model: m),
            claudeCodeJSON: claudeSnippet(root: root, key: key),
            openCodeJSON: openCodeSnippet(root: root, key: key)
        )
    }

    public func configure(
        client: ConnectClientID,
        baseURL: String,
        apiKey: String = "",
        selectedModel: String = "gemini-4-neon",
        activateAsDefault: Bool = false,
        models: [String] = []
    ) throws -> String {
        let root = normalizedBaseURL(baseURL)
        let key = effectiveAPIKey(apiKey)
        let model = selectedModel.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? "gemini-4-neon"
            : selectedModel.trimmingCharacters(in: .whitespacesAndNewlines)

        switch client {
        case .codex:
            return try configureCodex(
                root: root,
                apiKey: apiKey,
                model: model,
                activateAsDefault: activateAsDefault,
                models: models
            )
        case .claudeCode:
            return try configureClaudeCode(root: root, key: key)
        case .openCode:
            return try configureOpenCode(root: root, key: key)
        case .zed:
            return try configureZed(root: root)
        case .cline, .genericOpenAI:
            throw ClientConnectError.unsupportedOneClick(client)
        }
    }

    public func remove(client: ConnectClientID, baseURL: String? = nil) throws -> String {
        switch client {
        case .codex:
            return try removeCodex()
        case .claudeCode:
            let normalizedRoot = baseURL.map(normalizedBaseURL)
            return try removeClaudeCode(matchingGatewayRoot: normalizedRoot)
        case .openCode:
            return try removeOpenCode()
        case .zed:
            return try removeZed()
        case .cline, .genericOpenAI:
            throw ClientConnectError.unsupportedOneClick(client)
        }
    }

    // MARK: - Codex (~/.codex/config.toml + catalog JSON)

    public func writeCodexModelCatalog(models: [String] = []) throws -> URL {
        let list = models.isEmpty ? Self.defaultModels : models
        let catalogURL = codexModelCatalogURL()
        try ensureParentDir(for: catalogURL)
        let entries: [[String: Any]] = list.enumerated().map { idx, slug in
            [
                "slug": slug,
                "display_name": slug,
                "description": "Gemini Web Studio model (\(slug))",
                "default_reasoning_level": "medium",
                "supported_reasoning_levels": ["low", "medium", "high"],
                "shell_type": "unified_exec",
                "visibility": "list",
                "supported_in_api": true,
                "priority": idx,
                "context_window": 1_048_576,
                "effective_context_window_percent": 95,
                "input_modalities": ["text", "image"],
                "supports_reasoning_effort_updates": true,
            ]
        }
        let payload: [String: Any] = ["models": entries]
        let data = try JSONSerialization.data(withJSONObject: payload, options: [.prettyPrinted, .sortedKeys])
        try writeAtomically(String(decoding: data, as: UTF8.self), to: catalogURL)
        return catalogURL
    }

    private func codexSnippet(root: String, apiKey: String, model: String) -> String {
        let escapedURL = Self.escapeTOML("\(root)/v1")
        let escapedModel = Self.escapeTOML(model)
        let catalogPath = Self.escapeTOML(codexModelCatalogURL().path)
        var providerLines = [
            "[model_providers.gemini-web]",
            #"name = "Gemini Web Studio""#,
            "base_url = \"\(escapedURL)\"",
            #"wire_api = "responses""#,
            "requires_openai_auth = false",
        ]
        if let customKey = explicitCustomAPIKey(apiKey) {
            let escapedKey = Self.escapeTOML(customKey)
            providerLines.append("http_headers = { \"Authorization\" = \"Bearer \(escapedKey)\" }")
        }
        return """
        \(providerLines.joined(separator: "\n"))

        [profiles.gemini-web]
        model_provider = "gemini-web"
        model = "\(escapedModel)"
        model_catalog_json = "\(catalogPath)"
        """
    }

    private func detectCodex(root: String, apiKey: String, model: String) -> ConnectClientStatus {
        let url = configFileURL(for: .codex)!
        let exists = FileManager.default.fileExists(atPath: url.path)
        var configured = false
        var matchesGateway = false
        var isActiveDefault = false

        if exists, let text = try? String(contentsOf: url, encoding: .utf8) {
            if let body = Self.extractTOMLSectionBody(from: text, table: "model_providers", key: "gemini-web") {
                configured = true
                let kvs = Self.parseTOMLKeyValues(from: body)
                let configuredURL = kvs["base_url"]
                let configuredWire = kvs["wire_api"]
                let hasURL = configuredURL.map { normalizedBaseURL($0) == root } ?? false
                let hasResponses = configuredWire == "responses" || configuredWire == "chat"
                matchesGateway = hasURL && hasResponses
            }
            let topLevel = Self.parseTOMLKeyValues(from: Self.extractTopLevelTOMLBody(from: text))
            isActiveDefault = topLevel["model_provider"] == "gemini-web"
        }

        return ConnectClientStatus(
            id: .codex,
            name: "Codex CLI & Desktop",
            configPath: url.path,
            supportsOneClick: true,
            configFileExists: exists,
            isConfigured: configured,
            matchesCurrentGateway: matchesGateway,
            launchCommand: "codex -c model_provider=gemini-web -c model=\(Self.shellQuote(model))",
            snippet: codexSnippet(root: root, apiKey: apiKey, model: model),
            snippetTitle: "~/.codex/config.toml",
            isActiveDefault: isActiveDefault
        )
    }

    private func configureCodex(
        root: String,
        apiKey: String,
        model: String,
        activateAsDefault: Bool,
        models: [String]
    ) throws -> String {
        let catalogURL = try writeCodexModelCatalog(models: models)
        let standaloneURL = codexStandaloneConfigURL()
        let standaloneContent = """
        model_provider = "gemini-web"
        model = "\(Self.escapeTOML(model))"
        model_catalog_json = "\(Self.escapeTOML(catalogURL.path))"
        """
        try writeAtomically(standaloneContent, to: standaloneURL)

        let url = configFileURL(for: .codex)!
        try ensureParentDir(for: url)

        let existing: String
        if FileManager.default.fileExists(atPath: url.path) {
            do {
                existing = try String(contentsOf: url, encoding: .utf8)
            } catch {
                throw ClientConnectError.fileOperationFailed(
                    "Unable to read existing Codex config as UTF-8 (\(url.path)): \(error.localizedDescription)"
                )
            }
            try createBackupOnce(for: url)
        } else {
            existing = ""
        }

        var updated = Self.removeTOMLSection(from: existing, table: "model_providers", key: "gemini-web")
        updated = Self.removeTOMLSection(from: updated, table: "profiles", key: "gemini-web")
        if activateAsDefault {
            updated = Self.setTopLevelTOMLKey(in: updated, key: "model_provider", value: "\"gemini-web\"")
            updated = Self.setTopLevelTOMLKey(in: updated, key: "model", value: "\"\(Self.escapeTOML(model))\"")
            updated = Self.setTopLevelTOMLKey(in: updated, key: "model_catalog_json", value: "\"\(Self.escapeTOML(catalogURL.path))\"")
        }
        updated = updated.trimmingCharacters(in: .newlines)

        let block = codexSnippet(root: root, apiKey: apiKey, model: model)
        let finalContent = updated.isEmpty ? "\(block)\n" : "\(updated)\n\n\(block)\n"
        try writeAtomically(finalContent, to: url)
        return "Configured Codex provider & catalog in \(url.path)."
    }

    @discardableResult
    public func activateCodexDefaultProvider(
        enabled: Bool,
        model: String = "gemini-4-neon",
        models: [String] = []
    ) throws -> String {
        if enabled {
            let catalogURL = try writeCodexModelCatalog(models: models)
            let url = configFileURL(for: .codex)!
            try ensureParentDir(for: url)
            let existing = FileManager.default.fileExists(atPath: url.path)
                ? (try String(contentsOf: url, encoding: .utf8))
                : ""
            if FileManager.default.fileExists(atPath: url.path) {
                try createBackupOnce(for: url)
            }
            var updated = Self.setTopLevelTOMLKey(in: existing, key: "model_provider", value: "\"gemini-web\"")
            updated = Self.setTopLevelTOMLKey(in: updated, key: "model", value: "\"\(Self.escapeTOML(model))\"")
            updated = Self.setTopLevelTOMLKey(in: updated, key: "model_catalog_json", value: "\"\(Self.escapeTOML(catalogURL.path))\"")
            try writeAtomically(updated.trimmingCharacters(in: .newlines) + "\n", to: url)
            return "Set gemini-web as Codex default provider."
        }
        return try restoreCodexOpenAIDefault()
    }

    @discardableResult
    public func restoreCodexOpenAIDefault() throws -> String {
        guard let url = configFileURL(for: .codex),
              FileManager.default.fileExists(atPath: url.path)
        else {
            return "No Codex config found."
        }
        let existing = try String(contentsOf: url, encoding: .utf8)
        let topLevel = Self.parseTOMLKeyValues(from: Self.extractTopLevelTOMLBody(from: existing))
        let currentProvider = topLevel["model_provider"]
        let currentCatalog = topLevel["model_catalog_json"] ?? ""
        var updated = existing
        var changed = false
        if currentProvider == "gemini-web" {
            updated = Self.setTopLevelTOMLKey(in: updated, key: "model_provider", value: "\"openai\"")
            changed = true
        }
        if currentCatalog.contains("gemini-web-models.json") {
            updated = Self.removeTOMLKey(in: updated, key: "model_catalog_json")
            changed = true
        }
        guard changed else {
            return "Codex default provider is not set to gemini-web."
        }
        try createBackupOnce(for: url)
        try writeAtomically(updated.trimmingCharacters(in: .newlines) + "\n", to: url)
        return "Restored OpenAI default provider in Codex config."
    }

    private func removeCodex() throws -> String {
        let url = configFileURL(for: .codex)!
        guard FileManager.default.fileExists(atPath: url.path) else {
            return "No Codex config found at \(url.path)."
        }
        let existing: String
        do {
            existing = try String(contentsOf: url, encoding: .utf8)
        } catch {
            throw ClientConnectError.fileOperationFailed(
                "Unable to read existing Codex config as UTF-8 (\(url.path)): \(error.localizedDescription)"
            )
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
            "ANTHROPIC_BASE_URL": "\(Self.escapeJSON(root))",
            "ANTHROPIC_API_KEY": "\(Self.escapeJSON(key))"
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
           let json = try? readJSONObject(from: url, allowJSONC: false),
           let env = json["env"] as? [String: Any],
           let configuredURL = env["ANTHROPIC_BASE_URL"] as? String,
           !configuredURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        {
            let normConfigured = normalizedBaseURL(configuredURL)
            if normConfigured == root || Self.isLoopbackGatewayURL(configuredURL) {
                configured = true
                matchesGateway = (normConfigured == root)
            }
        }

        let launchCmd = "ANTHROPIC_BASE_URL=\(Self.shellQuote(root)) ANTHROPIC_API_KEY=\(Self.shellQuote(key)) claude --model \(Self.shellQuote(model))"
        return ConnectClientStatus(
            id: .claudeCode,
            name: "Claude Code",
            configPath: url.path,
            supportsOneClick: true,
            configFileExists: exists,
            isConfigured: configured,
            matchesCurrentGateway: matchesGateway,
            launchCommand: launchCmd,
            snippet: claudeSnippet(root: root, key: key),
            snippetTitle: "~/.claude/settings.json"
        )
    }

    private func configureClaudeCode(root: String, key: String) throws -> String {
        let url = configFileURL(for: .claudeCode)!
        try ensureParentDir(for: url)

        var rootObj: [String: Any] = [:]
        if FileManager.default.fileExists(atPath: url.path) {
            rootObj = try readJSONObject(from: url, allowJSONC: false)
            try createBackupOnce(for: url)
        }

        var env = (rootObj["env"] as? [String: Any]) ?? [:]
        env["ANTHROPIC_BASE_URL"] = root
        env["ANTHROPIC_API_KEY"] = key
        rootObj["env"] = env

        try writeJSONAtomically(rootObj, to: url)
        return "Configured Claude Code gateway env in \(url.path)."
    }

    private func removeClaudeCode(matchingGatewayRoot: String?) throws -> String {
        let url = configFileURL(for: .claudeCode)!
        guard FileManager.default.fileExists(atPath: url.path) else {
            return "No Claude Code settings found at \(url.path)."
        }
        var rootObj = try readJSONObject(from: url, allowJSONC: false)
        guard var env = rootObj["env"] as? [String: Any],
              let configuredURL = env["ANTHROPIC_BASE_URL"] as? String,
              Self.isLoopbackGatewayURL(configuredURL)
                  || (matchingGatewayRoot != nil && normalizedBaseURL(configuredURL) == matchingGatewayRoot)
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
                "baseURL": "\(Self.escapeJSON("\(root)/v1"))",
                "apiKey": "\(Self.escapeJSON(key))"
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
           let json = try? readJSONObject(from: url, allowJSONC: true),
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
            launchCommand: "opencode -m \(Self.shellQuote("gemini-web/\(model)"))",
            snippet: openCodeSnippet(root: root, key: key),
            snippetTitle: "~/.config/opencode/opencode.json"
        )
    }

    private func configureOpenCode(root: String, key: String) throws -> String {
        let url = configFileURL(for: .openCode)!
        try ensureParentDir(for: url)

        var rootObj: [String: Any] = [:]
        if FileManager.default.fileExists(atPath: url.path) {
            rootObj = try readJSONObject(from: url, allowJSONC: true)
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
        var rootObj = try readJSONObject(from: url, allowJSONC: true)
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

    // MARK: - Zed (~/.config/zed/settings.json)

    private static let zedProviderKey = "Gemini Web Studio"

    private func zedProviderDict(root: String) -> [String: Any] {
        [
            "api_url": "\(root)/v1",
            "available_models": [
                ["name": "gemini-4-neon", "display_name": "Gemini 4 Neon", "max_tokens": 1_048_576],
                ["name": "gemini-4-helium", "display_name": "Gemini 4 Helium", "max_tokens": 1_048_576],
                ["name": "gemini-4-carbon", "display_name": "Gemini 4 Carbon", "max_tokens": 1_048_576],
                ["name": "gemini-4-auto", "display_name": "Gemini 4 Auto", "max_tokens": 1_048_576],
            ],
        ]
    }

    private func zedSnippet(root: String) -> String {
        """
        {
          "language_models": {
            "openai_compatible": {
              "Gemini Web Studio": {
                "api_url": "\(Self.escapeJSON("\(root)/v1"))",
                "available_models": [
                  { "name": "gemini-4-neon", "display_name": "Gemini 4 Neon", "max_tokens": 1048576 },
                  { "name": "gemini-4-helium", "display_name": "Gemini 4 Helium", "max_tokens": 1048576 },
                  { "name": "gemini-4-carbon", "display_name": "Gemini 4 Carbon", "max_tokens": 1048576 },
                  { "name": "gemini-4-auto", "display_name": "Gemini 4 Auto", "max_tokens": 1048576 }
                ]
              }
            }
          }
        }
        """
    }

    private func detectZed(root: String, model: String) -> ConnectClientStatus {
        let url = configFileURL(for: .zed)!
        let exists = FileManager.default.fileExists(atPath: url.path)
        var configured = false
        var matchesGateway = false

        if exists,
           let json = try? readJSONObject(from: url, allowJSONC: true),
           let lms = json["language_models"] as? [String: Any],
           let compat = lms["openai_compatible"] as? [String: Any],
           let entry = compat[Self.zedProviderKey] as? [String: Any]
        {
            configured = true
            if let apiURL = entry["api_url"] as? String {
                matchesGateway = (normalizedBaseURL(apiURL) == root)
            }
        }

        return ConnectClientStatus(
            id: .zed,
            name: "Zed",
            configPath: url.path,
            supportsOneClick: true,
            configFileExists: exists,
            isConfigured: configured,
            matchesCurrentGateway: matchesGateway,
            launchCommand: curlResponsesTestCommand(baseURL: root, apiKey: "", model: model),
            snippet: zedSnippet(root: root),
            snippetTitle: "~/.config/zed/settings.json"
        )
    }

    private func configureZed(root: String) throws -> String {
        let url = configFileURL(for: .zed)!
        try ensureParentDir(for: url)

        var rootObj: [String: Any] = [:]
        if FileManager.default.fileExists(atPath: url.path) {
            rootObj = try readJSONObject(from: url, allowJSONC: true)
            try createBackupOnce(for: url)
        }

        var lms = (rootObj["language_models"] as? [String: Any]) ?? [:]
        var compat = (lms["openai_compatible"] as? [String: Any]) ?? [:]
        compat[Self.zedProviderKey] = zedProviderDict(root: root)
        lms["openai_compatible"] = compat
        rootObj["language_models"] = lms

        try writeJSONAtomically(rootObj, to: url)
        return "Configured Zed OpenAI-compatible provider in \(url.path)."
    }

    private func removeZed() throws -> String {
        let url = configFileURL(for: .zed)!
        guard FileManager.default.fileExists(atPath: url.path) else {
            return "No Zed settings found at \(url.path)."
        }
        var rootObj = try readJSONObject(from: url, allowJSONC: true)
        guard var lms = rootObj["language_models"] as? [String: Any],
              var compat = lms["openai_compatible"] as? [String: Any],
              compat[Self.zedProviderKey] != nil
        else {
            return "No Gemini Web Studio provider found in Zed settings."
        }

        try createBackupOnce(for: url)
        compat.removeValue(forKey: Self.zedProviderKey)
        lms["openai_compatible"] = compat
        rootObj["language_models"] = lms
        try writeJSONAtomically(rootObj, to: url)
        return "Removed Gemini Web Studio provider from Zed settings."
    }

    // MARK: - Guided Manual Apps (Cline & Generic OpenAI/Anthropic)

    private func clineGuide(root: String, key: String, model: String) -> ConnectClientStatus {
        let snippet = """
        API Provider: OpenAI Compatible
        Base URL: \(root)/v1
        API Key: \(key)
        Model ID: \(model)
        """
        return ConnectClientStatus(
            id: .cline,
            name: "Cline (VS Code)",
            configPath: nil,
            supportsOneClick: false,
            configFileExists: false,
            isConfigured: false,
            matchesCurrentGateway: false,
            launchCommand: curlResponsesTestCommand(baseURL: root, apiKey: key, model: model),
            snippet: snippet,
            snippetTitle: "Cline OpenAI Compatible Settings"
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
            name: "通用 OpenAI / Anthropic 客户端",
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

    // MARK: - TOML Top-Level Key Helpers

    private static func extractTopLevelTOMLBody(from text: String) -> String {
        var lines: [String] = []
        for line in text.split(whereSeparator: \.isNewline) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("[") { break }
            lines.append(String(line))
        }
        return lines.joined(separator: "\n")
    }

    private static func matchesTOMLKeyLine(_ trimmed: String, key: String) -> Bool {
        for candidate in [key, "\"\(key)\"", "'\(key)'"] {
            if trimmed.hasPrefix(candidate) {
                let rest = trimmed.dropFirst(candidate.count).trimmingCharacters(in: .whitespaces)
                if rest.hasPrefix("=") {
                    return true
                }
            }
        }
        return false
    }

    private static func updateTOMLMultilineQuoteState(_ line: String, activeQuote: inout String?) {
        let delimiters = ["\"\"\"", "'''"]
        var idx = line.startIndex
        while idx < line.endIndex {
            if let quote = activeQuote {
                if line[idx...].hasPrefix(quote) {
                    activeQuote = nil
                    idx = line.index(idx, offsetBy: 3)
                    continue
                }
                idx = line.index(after: idx)
            } else {
                if line[idx] == "#" {
                    break
                }
                var matched = false
                for delim in delimiters where line[idx...].hasPrefix(delim) {
                    activeQuote = delim
                    idx = line.index(idx, offsetBy: 3)
                    matched = true
                    break
                }
                if !matched {
                    idx = line.index(after: idx)
                }
            }
        }
    }

    private static func setTopLevelTOMLKey(in text: String, key: String, value: String) -> String {
        var lines = text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).map(String.init)
        var inTable = false
        var activeQuote: String? = nil
        var replaced = false
        var firstTableIndex: Int? = nil
        for i in 0..<lines.count {
            let trimmed = lines[i].trimmingCharacters(in: .whitespaces)
            let wasInMultiline = activeQuote != nil
            if !wasInMultiline && trimmed.hasPrefix("[") {
                inTable = true
                if firstTableIndex == nil { firstTableIndex = i }
                continue
            }
            if !wasInMultiline && !inTable && matchesTOMLKeyLine(trimmed, key: key) {
                lines[i] = "\(key) = \(value)"
                replaced = true
                break
            }
            updateTOMLMultilineQuoteState(lines[i], activeQuote: &activeQuote)
        }
        if !replaced {
            let insertAt = firstTableIndex ?? lines.count
            lines.insert("\(key) = \(value)", at: insertAt)
        }
        return lines.joined(separator: "\n")
    }

    private static func removeTOMLKey(in text: String, key: String) -> String {
        let lines = text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).map(String.init)
        var inTable = false
        var activeQuote: String? = nil
        var out: [String] = []
        for line in lines {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            let wasInMultiline = activeQuote != nil
            if !wasInMultiline && trimmed.hasPrefix("[") {
                inTable = true
                out.append(line)
                continue
            }
            if !wasInMultiline && !inTable && matchesTOMLKeyLine(trimmed, key: key) {
                continue
            }
            updateTOMLMultilineQuoteState(line, activeQuote: &activeQuote)
            out.append(line)
        }
        return out.joined(separator: "\n")
    }
}
