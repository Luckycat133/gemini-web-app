import Foundation

extension ClientConnectService {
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

    func codexSnippet(root: String, apiKey: String, model: String) -> String {
        let escapedURL = Self.escapeTOML("\(root)/v1")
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
        return providerLines.joined(separator: "\n")
    }

    func detectCodex(root: String, apiKey: String, model: String) -> ConnectClientStatus {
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

    func configureCodex(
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

    func removeCodex() throws -> String {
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

}
