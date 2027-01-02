import Foundation

public enum ClientConnectError: LocalizedError, Sendable {
    case unsupportedOneClick(ConnectClientID)
    case invalidJSON(String)
    case fileOperationFailed(String)

    public var errorDescription: String? {
        switch self {
        case .unsupportedOneClick(let client): "\(client.displayName) uses manual GUI setup; copy the fields or snippet directly."
        case .invalidJSON(let path): "Existing config file is not a valid JSON object: \(path)"
        case .fileOperationFailed(let reason): reason
        }
    }
}

public struct ClientConnectService: Sendable {
    public static let defaultModels = ["gemini-4-auto", "gemini-4-helium", "gemini-4-neon", "gemini-4-carbon"]
    static let modelDisplayList: [(id: String, name: String)] = [
        ("gemini-4-auto", "Gemini 4 Auto"),
        ("gemini-4-helium", "Gemini 4 Helium"),
        ("gemini-4-neon", "Gemini 4 Neon"),
        ("gemini-4-carbon", "Gemini 4 Carbon"),
    ]

    public let homeDirectory: URL
    public let environment: [String: String]

    public init(
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser,
        environment: [String: String] = ProcessInfo.processInfo.environment
    ) {
        self.homeDirectory = homeDirectory
        self.environment = environment
    }

    public func codexHomeDirectory() -> URL {
        if let raw = environment["CODEX_HOME"]?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty {
            if raw == "~" { return homeDirectory }
            if raw.hasPrefix("~/") { return homeDirectory.appendingPathComponent(String(raw.dropFirst(2)), isDirectory: true) }
            return URL(fileURLWithPath: raw, isDirectory: true)
        }
        return homeDirectory.appendingPathComponent(".codex", isDirectory: true)
    }

    public func normalizedBaseURL(_ raw: String) -> String {
        var trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        while trimmed.hasSuffix("/") { trimmed.removeLast() }
        if trimmed.lowercased().hasSuffix("/v1") { trimmed = String(trimmed.dropLast(3)) }
        return trimmed.isEmpty ? "http://127.0.0.1:18090" : trimmed
    }

    public func effectiveAPIKey(_ raw: String) -> String {
        let t = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return t.isEmpty ? "local" : t
    }

    func explicitCustomAPIKey(_ raw: String) -> String? {
        let t = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return (!t.isEmpty && t != "local") ? t : nil
    }

    private func resolvedModel(_ raw: String) -> String {
        let t = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return t.isEmpty ? "gemini-4-neon" : t
    }

    public func endpointSummary(baseURL: String, apiKey: String = "", liveModels: [String] = []) -> GatewayEndpointSummary {
        let root = normalizedBaseURL(baseURL)
        return GatewayEndpointSummary(
            baseURL: root,
            openAIBaseURL: "\(root)/v1",
            anthropicBaseURL: root,
            responsesURL: "\(root)/v1/responses",
            chatCompletionsURL: "\(root)/v1/chat/completions",
            messagesURL: "\(root)/v1/messages",
            apiKeyPlaceholder: effectiveAPIKey(apiKey),
            models: liveModels.isEmpty ? Self.defaultModels : liveModels
        )
    }

    public func configFileURL(for client: ConnectClientID) -> URL? {
        switch client {
        case .codex: codexHomeDirectory().appendingPathComponent("config.toml")
        case .claudeCode: homeDirectory.appendingPathComponent(".claude/settings.json")
        case .openCode: homeDirectory.appendingPathComponent(".config/opencode/opencode.json")
        case .zed: homeDirectory.appendingPathComponent(".config/zed/settings.json")
        case .hermes, .cursor, .cline, .genericOpenAI: nil
        }
    }

    public func codexModelCatalogURL() -> URL { codexHomeDirectory().appendingPathComponent("gemini-web-models.json") }
    public func codexStandaloneConfigURL() -> URL { codexHomeDirectory().appendingPathComponent("gemini-web.config.toml") }

    public func detectAll(baseURL: String, apiKey: String = "", selectedModel: String = "gemini-4-neon") -> [ConnectClientStatus] {
        let root = normalizedBaseURL(baseURL), key = effectiveAPIKey(apiKey), model = resolvedModel(selectedModel)
        return [
            detectCodex(root: root, apiKey: apiKey, model: model),
            detectClaudeCode(root: root, key: key, model: model),
            detectOpenCode(root: root, key: key, model: model),
            detectZed(root: root, model: model),
            hermesGuide(root: root, key: key, model: model),
            cursorGuide(root: root, key: key, model: model),
            clineGuide(root: root, key: key, model: model),
            genericOpenAIGuide(root: root, key: key, model: model),
        ]
    }

    public func curlResponsesTestCommand(baseURL: String, apiKey: String = "", model: String = "gemini-4-helium") -> String {
        let root = normalizedBaseURL(baseURL), key = effectiveAPIKey(apiKey), m = Self.escapeJSON(model)
        let bearer = Self.shellQuote("Authorization: Bearer \(key)")
        return [
            "curl -s \(Self.shellQuote("\(root)/v1/responses")) \\\n  -H \(bearer) \\\n  -H 'Content-Type: application/json' \\\n  -d \(Self.shellQuote("{\"model\":\"\(m)\",\"input\":\"Reply with OK\"}"))",
            "curl -s \(Self.shellQuote("\(root)/v1/chat/completions")) \\\n  -H \(bearer) \\\n  -H 'Content-Type: application/json' \\\n  -d \(Self.shellQuote("{\"model\":\"\(m)\",\"messages\":[{\"role\":\"user\",\"content\":\"Reply with OK\"}]}"))",
            "curl -s \(Self.shellQuote("\(root)/v1/messages")) \\\n  -H \(Self.shellQuote("x-api-key: \(key)")) \\\n  -H 'Content-Type: application/json' \\\n  -d \(Self.shellQuote("{\"model\":\"\(m)\",\"max_tokens\":64,\"messages\":[{\"role\":\"user\",\"content\":\"Reply with OK\"}]}"))",
        ].joined(separator: "\n\n")
    }

    public func remoteSyncBundle(targetBaseURL: String, apiKey: String = "", model: String = "gemini-4-neon") -> RemoteSyncBundle {
        let root = normalizedBaseURL(targetBaseURL), key = effectiveAPIKey(apiKey), m = resolvedModel(model)
        let shellEnv = """
        export GEMINI_GATEWAY_BASE_URL=\(Self.shellQuote(root))
        export OPENAI_BASE_URL=\(Self.shellQuote("\(root)/v1"))
        export ANTHROPIC_BASE_URL=\(Self.shellQuote(root))
        export ANTHROPIC_API_KEY=\(Self.shellQuote(key))
        """
        return RemoteSyncBundle(
            targetBaseURL: root, apiKey: key, model: m, shellEnvExport: shellEnv,
            codexConfigTOML: codexSnippet(root: root, apiKey: apiKey, model: m),
            claudeCodeJSON: claudeSnippet(root: root, key: key),
            openCodeJSON: openCodeSnippet(root: root, key: key)
        )
    }

    public func configure(
        client: ConnectClientID, baseURL: String, apiKey: String = "",
        selectedModel: String = "gemini-4-neon", activateAsDefault: Bool = false, models: [String] = []
    ) throws -> String {
        let root = normalizedBaseURL(baseURL), key = effectiveAPIKey(apiKey), model = resolvedModel(selectedModel)
        switch client {
        case .codex: return try configureCodex(root: root, apiKey: apiKey, model: model, activateAsDefault: activateAsDefault, models: models)
        case .claudeCode: return try configureClaudeCode(root: root, key: key)
        case .openCode: return try configureOpenCode(root: root, key: key)
        case .zed: return try configureZed(root: root)
        case .hermes, .cursor, .cline, .genericOpenAI: throw ClientConnectError.unsupportedOneClick(client)
        }
    }

    public func remove(client: ConnectClientID, baseURL: String? = nil) throws -> String {
        switch client {
        case .codex: return try removeCodex()
        case .claudeCode: return try removeClaudeCode(matchingGatewayRoot: baseURL.map(normalizedBaseURL))
        case .openCode: return try removeOpenCode()
        case .zed: return try removeZed()
        case .hermes, .cursor, .cline, .genericOpenAI: throw ClientConnectError.unsupportedOneClick(client)
        }
    }

    // MARK: - Codex

    public func writeCodexModelCatalog(models: [String] = []) throws -> URL {
        let catalogURL = codexModelCatalogURL()
        try ensureParentDir(for: catalogURL)
        let entries: [[String: Any]] = (models.isEmpty ? Self.defaultModels : models).enumerated().map { idx, slug in
            [
                "slug": slug, "display_name": slug, "description": "Gemini Web Studio model (\(slug))",
                "default_reasoning_level": "medium", "supported_reasoning_levels": ["low", "medium", "high"],
                "shell_type": "unified_exec", "visibility": "list", "supported_in_api": true,
                "priority": idx, "context_window": 1_048_576, "effective_context_window_percent": 95,
                "input_modalities": ["text", "image"], "supports_reasoning_effort_updates": true,
            ]
        }
        try writeJSONAtomically(["models": entries], to: catalogURL)
        return catalogURL
    }

    func codexSnippet(root: String, apiKey: String, model: String) -> String {
        var lines = [
            "[model_providers.gemini-web]",
            #"name = "Gemini Web Studio""#,
            "base_url = \"\(Self.escapeTOML("\(root)/v1"))\"",
            #"wire_api = "responses""#,
            "requires_openai_auth = false",
        ]
        if let customKey = explicitCustomAPIKey(apiKey) {
            lines.append("http_headers = { \"Authorization\" = \"Bearer \(Self.escapeTOML(customKey))\" }")
        }
        return lines.joined(separator: "\n")
    }

    private func applyCodexDefaultKeys(to text: String, model: String, catalogPath: String) -> String {
        var updated = Self.setTopLevelTOMLKey(in: text, key: "model_provider", value: "\"gemini-web\"")
        updated = Self.setTopLevelTOMLKey(in: updated, key: "model", value: "\"\(Self.escapeTOML(model))\"")
        return Self.setTopLevelTOMLKey(in: updated, key: "model_catalog_json", value: "\"\(Self.escapeTOML(catalogPath))\"")
    }

    func detectCodex(root: String, apiKey: String, model: String) -> ConnectClientStatus {
        let url = configFileURL(for: .codex)!
        let exists = FileManager.default.fileExists(atPath: url.path)
        var configured = false, matchesGateway = false, isActiveDefault = false
        if exists, let text = try? String(contentsOf: url, encoding: .utf8) {
            if let body = Self.extractTOMLSectionBody(from: text, table: "model_providers", key: "gemini-web") {
                configured = true
                let kvs = Self.parseTOMLKeyValues(from: body)
                matchesGateway = (kvs["base_url"].map { normalizedBaseURL($0) == root } ?? false)
                    && (kvs["wire_api"] == "responses" || kvs["wire_api"] == "chat")
            }
            isActiveDefault = Self.parseTOMLKeyValues(from: Self.extractTopLevelTOMLBody(from: text))["model_provider"] == "gemini-web"
        }
        return ConnectClientStatus(
            id: .codex, name: "Codex CLI & Desktop", configPath: url.path, supportsOneClick: true,
            configFileExists: exists, isConfigured: configured, matchesCurrentGateway: matchesGateway,
            launchCommand: "codex -c model_provider=gemini-web -c model=\(Self.shellQuote(model))",
            snippet: codexSnippet(root: root, apiKey: apiKey, model: model),
            snippetTitle: "~/.codex/config.toml", isActiveDefault: isActiveDefault
        )
    }

    private func readUTF8OrThrow(_ url: URL) throws -> String {
        do { return try String(contentsOf: url, encoding: .utf8) }
        catch { throw ClientConnectError.fileOperationFailed("Unable to read existing Codex config as UTF-8 (\(url.path)): \(error.localizedDescription)") }
    }

    func configureCodex(root: String, apiKey: String, model: String, activateAsDefault: Bool, models: [String]) throws -> String {
        let catalogURL = try writeCodexModelCatalog(models: models)
        try writeAtomically(
            "model_provider = \"gemini-web\"\nmodel = \"\(Self.escapeTOML(model))\"\nmodel_catalog_json = \"\(Self.escapeTOML(catalogURL.path))\"",
            to: codexStandaloneConfigURL()
        )
        let url = configFileURL(for: .codex)!
        try ensureParentDir(for: url)
        var existing = ""
        if FileManager.default.fileExists(atPath: url.path) {
            existing = try readUTF8OrThrow(url)
            try createBackupOnce(for: url)
        }
        var updated = Self.removeTOMLSection(from: Self.removeTOMLSection(from: existing, table: "model_providers", key: "gemini-web"), table: "profiles", key: "gemini-web")
        if activateAsDefault { updated = applyCodexDefaultKeys(to: updated, model: model, catalogPath: catalogURL.path) }
        updated = updated.trimmingCharacters(in: .newlines)
        let block = codexSnippet(root: root, apiKey: apiKey, model: model)
        try writeAtomically(updated.isEmpty ? "\(block)\n" : "\(updated)\n\n\(block)\n", to: url)
        return "Configured Codex provider & catalog in \(url.path)."
    }

    @discardableResult
    public func activateCodexDefaultProvider(enabled: Bool, model: String = "gemini-4-neon", models: [String] = []) throws -> String {
        guard enabled else { return try restoreCodexOpenAIDefault() }
        let catalogURL = try writeCodexModelCatalog(models: models)
        let url = configFileURL(for: .codex)!
        try ensureParentDir(for: url)
        let exists = FileManager.default.fileExists(atPath: url.path)
        let existing = exists ? try String(contentsOf: url, encoding: .utf8) : ""
        if exists { try createBackupOnce(for: url) }
        let updated = applyCodexDefaultKeys(to: existing, model: model, catalogPath: catalogURL.path)
        try writeAtomically(updated.trimmingCharacters(in: .newlines) + "\n", to: url)
        return "Set gemini-web as Codex default provider."
    }

    @discardableResult
    public func restoreCodexOpenAIDefault() throws -> String {
        guard let url = configFileURL(for: .codex), FileManager.default.fileExists(atPath: url.path) else {
            return "No Codex config found."
        }
        let existing = try String(contentsOf: url, encoding: .utf8)
        let topLevel = Self.parseTOMLKeyValues(from: Self.extractTopLevelTOMLBody(from: existing))
        var updated = existing
        var changed = false
        if topLevel["model_provider"] == "gemini-web" {
            updated = Self.setTopLevelTOMLKey(in: updated, key: "model_provider", value: "\"openai\"")
            changed = true
        }
        if (topLevel["model_catalog_json"] ?? "").contains("gemini-web-models.json") {
            updated = Self.removeTOMLKey(in: updated, key: "model_catalog_json")
            changed = true
        }
        guard changed else { return "Codex default provider is not set to gemini-web." }
        try createBackupOnce(for: url)
        try writeAtomically(updated.trimmingCharacters(in: .newlines) + "\n", to: url)
        return "Restored OpenAI default provider in Codex config."
    }

    func removeCodex() throws -> String {
        let url = configFileURL(for: .codex)!
        guard FileManager.default.fileExists(atPath: url.path) else { return "No Codex config found at \(url.path)." }
        let existing = try readUTF8OrThrow(url)
        let hasAny = Self.extractTOMLSectionBody(from: existing, table: "model_providers", key: "gemini-web") != nil
            || Self.extractTOMLSectionBody(from: existing, table: "profiles", key: "gemini-web") != nil
        guard hasAny else { return "No gemini-web provider found in Codex config." }
        try createBackupOnce(for: url)
        let updated = Self.removeTOMLSection(
            from: Self.removeTOMLSection(from: existing, table: "model_providers", key: "gemini-web"),
            table: "profiles", key: "gemini-web"
        ).trimmingCharacters(in: .newlines)
        try writeAtomically(updated.isEmpty ? "" : "\(updated)\n", to: url)
        return "Removed gemini-web provider from Codex config."
    }
}
