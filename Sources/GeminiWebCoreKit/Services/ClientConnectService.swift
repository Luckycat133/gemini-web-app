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
            detectCodex(root: root, apiKey: apiKey, model: model),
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
        let payload = "{\"model\":\"\(Self.escapeJSON(model))\",\"input\":\"Reply with OK\"}"
        return """
        curl -s \(Self.shellQuote("\(root)/v1/responses")) \\
          -H \(Self.shellQuote("Authorization: Bearer \(key)")) \\
          -H 'Content-Type: application/json' \\
          -d \(Self.shellQuote(payload))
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
            return try configureCodex(root: root, apiKey: apiKey, model: model)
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

    private func codexSnippet(root: String, apiKey: String, model: String) -> String {
        let escapedURL = Self.escapeTOML("\(root)/v1")
        let escapedModel = Self.escapeTOML(model)
        var providerLines = [
            "[model_providers.gemini-web]",
            #"name = "Gemini Web Studio""#,
            #"base_url = "\#(escapedURL)""#,
            #"wire_api = "responses""#,
            "requires_openai_auth = false",
        ]
        if let customKey = explicitCustomAPIKey(apiKey) {
            let escapedKey = Self.escapeTOML(customKey)
            providerLines.append(#"http_headers = { "Authorization" = "Bearer \#(escapedKey)" }"#)
        }
        return """
        \(providerLines.joined(separator: "\n"))

        [profiles.gemini-web]
        model_provider = "gemini-web"
        model = "\(escapedModel)"
        """
    }

    private func detectCodex(root: String, apiKey: String, model: String) -> ConnectClientStatus {
        let url = configFileURL(for: .codex)!
        let exists = FileManager.default.fileExists(atPath: url.path)
        var configured = false
        var matchesGateway = false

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
            snippet: codexSnippet(root: root, apiKey: apiKey, model: model),
            snippetTitle: "~/.codex/config.toml"
        )
    }

    private func configureCodex(root: String, apiKey: String, model: String) throws -> String {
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
        updated = updated.trimmingCharacters(in: .newlines)

        let block = codexSnippet(root: root, apiKey: apiKey, model: model)
        let finalContent = updated.isEmpty ? "\(block)\n" : "\(updated)\n\n\(block)\n"
        try writeAtomically(finalContent, to: url)
        return "Configured Codex provider & profile in \(url.path) (run: codex -p gemini-web)."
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

    private func removeClaudeCode() throws -> String {
        let url = configFileURL(for: .claudeCode)!
        guard FileManager.default.fileExists(atPath: url.path) else {
            return "No Claude Code settings found at \(url.path)."
        }
        var rootObj = try readJSONObject(from: url, allowJSONC: false)
        guard var env = rootObj["env"] as? [String: Any],
              let configuredURL = env["ANTHROPIC_BASE_URL"] as? String,
              Self.isLoopbackGatewayURL(configuredURL)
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

    // MARK: - Guided Manual Apps (AI IDEs & Generic OpenAI/Responses/Anthropic Apps)

    private func aiIDEsGuide(root: String, key: String, model: String) -> ConnectClientStatus {
        let snippet = """
        Base URL (OpenAI / Responses): \(root)/v1
        API Key: \(key)
        Model: \(model)

        Zed (~/.config/zed/settings.json -> language_models.openai_compatible):
        "api_url": "\(Self.escapeJSON("\(root)/v1"))"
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

    // MARK: - TOML Section Helpers (Comment-, Quote-, Multiline-, and Subtable-Aware)

    static func stripTOMLComment(_ line: String) -> String {
        var inDouble = false
        var inSingle = false
        var escaped = false
        var out = ""
        for ch in line {
            if escaped {
                out.append(ch)
                escaped = false
                continue
            }
            if inDouble {
                out.append(ch)
                if ch == "\\" {
                    escaped = true
                } else if ch == "\"" {
                    inDouble = false
                }
                continue
            }
            if inSingle {
                out.append(ch)
                if ch == "'" {
                    inSingle = false
                }
                continue
            }
            if ch == "#" {
                break
            }
            if ch == "\"" {
                inDouble = true
            } else if ch == "'" {
                inSingle = true
            }
            out.append(ch)
        }
        return out
    }

    private static func splitTOMLDottedHeader(_ inner: String) -> [String] {
        var parts: [String] = []
        var current = ""
        var inDouble = false
        var inSingle = false
        var escaped = false
        for ch in inner {
            if escaped {
                current.append(ch)
                escaped = false
                continue
            }
            if inDouble {
                if ch == "\\" {
                    escaped = true
                } else if ch == "\"" {
                    inDouble = false
                } else {
                    current.append(ch)
                }
                continue
            }
            if inSingle {
                if ch == "'" {
                    inSingle = false
                } else {
                    current.append(ch)
                }
                continue
            }
            if ch == "\"" {
                inDouble = true
            } else if ch == "'" {
                inSingle = true
            } else if ch == "." {
                parts.append(current.trimmingCharacters(in: .whitespaces))
                current = ""
            } else {
                current.append(ch)
            }
        }
        parts.append(current.trimmingCharacters(in: .whitespaces))
        return parts
    }

    static func matchesTOMLSectionHeader(_ line: String, table: String, key: String) -> Bool {
        let stripped = stripTOMLComment(line).trimmingCharacters(in: .whitespaces)
        guard stripped.hasPrefix("["), stripped.hasSuffix("]"), !stripped.hasPrefix("[[") else {
            return false
        }
        let inner = String(stripped.dropFirst().dropLast()).trimmingCharacters(in: .whitespaces)
        let parts = splitTOMLDottedHeader(inner)
        return parts.count >= 2 && parts[0] == table && parts[1] == key
    }

    static func isAnyTOMLHeader(_ line: String) -> Bool {
        let stripped = stripTOMLComment(line).trimmingCharacters(in: .whitespaces)
        if stripped.hasPrefix("[[") && stripped.hasSuffix("]]") && stripped.count > 4 {
            return true
        }
        guard stripped.hasPrefix("["), stripped.hasSuffix("]"), stripped.count > 2 else {
            return false
        }
        // Reject array literals like `["a", "b"]` by checking no unquoted comma exists
        let inner = String(stripped.dropFirst().dropLast())
        var inDouble = false
        var inSingle = false
        var escaped = false
        for ch in inner {
            if escaped { escaped = false; continue }
            if inDouble {
                if ch == "\\" { escaped = true }
                else if ch == "\"" { inDouble = false }
            } else if inSingle {
                if ch == "'" { inSingle = false }
            } else if ch == "\"" {
                inDouble = true
            } else if ch == "'" {
                inSingle = true
            } else if ch == "," || ch == "=" {
                return false
            }
        }
        return !inDouble && !inSingle
    }

    private struct TOMLLexState {
        var multilineDouble = false
        var multilineSingle = false
        var bracketDepth = 0

        var isInsideMultilineConstruct: Bool {
            multilineDouble || multilineSingle || bracketDepth > 0
        }

        mutating func consume(line: String) {
            let chars = Array(line)
            var i = 0
            var inDouble = false
            var inSingle = false
            while i < chars.count {
                if multilineDouble {
                    if chars[i] == "\\" {
                        i += 2
                        continue
                    }
                    if i + 2 < chars.count && chars[i] == "\"" && chars[i + 1] == "\"" && chars[i + 2] == "\"" {
                        multilineDouble = false
                        i += 3
                        continue
                    }
                    i += 1
                    continue
                }
                if multilineSingle {
                    if i + 2 < chars.count && chars[i] == "'" && chars[i + 1] == "'" && chars[i + 2] == "'" {
                        multilineSingle = false
                        i += 3
                        continue
                    }
                    i += 1
                    continue
                }
                if inDouble {
                    if chars[i] == "\\" {
                        i += 2
                        continue
                    }
                    if chars[i] == "\"" {
                        inDouble = false
                    }
                    i += 1
                    continue
                }
                if inSingle {
                    if chars[i] == "'" {
                        inSingle = false
                    }
                    i += 1
                    continue
                }
                let ch = chars[i]
                if ch == "#" {
                    break
                }
                if i + 2 < chars.count && ch == "\"" && chars[i + 1] == "\"" && chars[i + 2] == "\"" {
                    multilineDouble = true
                    i += 3
                    continue
                }
                if i + 2 < chars.count && ch == "'" && chars[i + 1] == "'" && chars[i + 2] == "'" {
                    multilineSingle = true
                    i += 3
                    continue
                }
                if ch == "\"" {
                    inDouble = true
                } else if ch == "'" {
                    inSingle = true
                } else if ch == "[" {
                    bracketDepth += 1
                } else if ch == "]" {
                    bracketDepth = max(0, bracketDepth - 1)
                }
                i += 1
            }
        }
    }

    static func extractTOMLSectionBody(from text: String, table: String, key: String) -> String? {
        let lines = text.components(separatedBy: .newlines)
        var inside = false
        var collected: [String] = []
        var lex = TOMLLexState()

        for line in lines {
            let atTopLevel = !lex.isInsideMultilineConstruct
            if atTopLevel && isAnyTOMLHeader(line) {
                let stripped = stripTOMLComment(line).trimmingCharacters(in: .whitespaces)
                let inner = stripped.hasPrefix("[[") ? "" : String(stripped.dropFirst().dropLast())
                let parts = splitTOMLDottedHeader(inner)
                let isExactTarget = !stripped.hasPrefix("[[") && parts.count == 2 && parts[0] == table && parts[1] == key
                if inside {
                    break
                }
                if isExactTarget {
                    inside = true
                    continue
                }
            } else if inside {
                collected.append(line)
            }
            lex.consume(line: line)
        }
        return inside ? collected.joined(separator: "\n") : nil
    }

    static func removeTOMLSection(from text: String, table: String, key: String) -> String {
        let lines = text.components(separatedBy: .newlines)
        var result: [String] = []
        var skipping = false
        var lex = TOMLLexState()

        for line in lines {
            let atTopLevel = !lex.isInsideMultilineConstruct
            if atTopLevel && isAnyTOMLHeader(line) {
                if matchesTOMLSectionHeader(line, table: table, key: key) {
                    skipping = true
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
            lex.consume(line: line)
        }
        return result.joined(separator: "\n")
    }

    static func parseTOMLKeyValues(from body: String) -> [String: String] {
        var out: [String: String] = [:]
        for line in body.components(separatedBy: .newlines) {
            let stripped = stripTOMLComment(line).trimmingCharacters(in: .whitespaces)
            guard !stripped.isEmpty, let eqIdx = stripped.firstIndex(of: "=") else { continue }
            let rawKey = stripped[..<eqIdx].trimmingCharacters(in: .whitespaces)
            let rawVal = stripped[stripped.index(after: eqIdx)...].trimmingCharacters(in: .whitespaces)
            guard !rawKey.isEmpty, !rawVal.isEmpty else { continue }
            if rawVal.hasPrefix("\"") && rawVal.hasSuffix("\"") && rawVal.count >= 2 {
                let inner = String(rawVal.dropFirst().dropLast())
                    .replacingOccurrences(of: #"\""#, with: "\"")
                    .replacingOccurrences(of: #"\\"#, with: "\\")
                out[rawKey] = inner
            } else if rawVal.hasPrefix("'") && rawVal.hasSuffix("'") && rawVal.count >= 2 {
                out[rawKey] = String(rawVal.dropFirst().dropLast())
            } else {
                out[rawKey] = rawVal
            }
        }
        return out
    }

    // MARK: - Escaping, Loopback Guard, and JSON/JSONC Helpers

    static func isLoopbackGatewayURL(_ rawURL: String) -> Bool {
        let trimmed = rawURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed), let host = url.host?.lowercased() else {
            return false
        }
        return host == "127.0.0.1" || host == "localhost" || host == "::1" || host == "[::1]"
    }

    static func escapeTOML(_ value: String) -> String {
        value
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
            .replacingOccurrences(of: "\n", with: "\\n")
            .replacingOccurrences(of: "\r", with: "\\r")
            .replacingOccurrences(of: "\t", with: "\\t")
    }

    static func escapeJSON(_ value: String) -> String {
        escapeTOML(value)
    }

    static func shellQuote(_ value: String) -> String {
        if value.range(of: #"^[A-Za-z0-9_./:@=-]+$"#, options: .regularExpression) != nil {
            return value
        }
        return "'\(value.replacingOccurrences(of: "'", with: #"'\''"#))'"
    }

    static func stripJSONC(_ text: String) -> String {
        let chars = Array(text)
        var noComments: [Character] = []
        var i = 0
        var inString = false
        var escaped = false

        while i < chars.count {
            let ch = chars[i]
            if inString {
                noComments.append(ch)
                if escaped {
                    escaped = false
                } else if ch == "\\" {
                    escaped = true
                } else if ch == "\"" {
                    inString = false
                }
                i += 1
                continue
            }
            if ch == "\"" {
                inString = true
                noComments.append(ch)
                i += 1
                continue
            }
            if ch == "/" && i + 1 < chars.count && chars[i + 1] == "/" {
                i += 2
                while i < chars.count && chars[i] != "\n" {
                    i += 1
                }
                continue
            }
            if ch == "/" && i + 1 < chars.count && chars[i + 1] == "*" {
                i += 2
                while i + 1 < chars.count && !(chars[i] == "*" && chars[i + 1] == "/") {
                    i += 1
                }
                i += 2
                continue
            }
            noComments.append(ch)
            i += 1
        }

        // Remove trailing commas before `}` or `]` outside strings
        var out: [Character] = []
        inString = false
        escaped = false
        var j = 0
        while j < noComments.count {
            let ch = noComments[j]
            if inString {
                out.append(ch)
                if escaped {
                    escaped = false
                } else if ch == "\\" {
                    escaped = true
                } else if ch == "\"" {
                    inString = false
                }
                j += 1
                continue
            }
            if ch == "\"" {
                inString = true
                out.append(ch)
                j += 1
                continue
            }
            if ch == "," {
                var k = j + 1
                while k < noComments.count && noComments[k].isWhitespace {
                    k += 1
                }
                if k < noComments.count && (noComments[k] == "}" || noComments[k] == "]") {
                    j += 1
                    continue
                }
            }
            out.append(ch)
            j += 1
        }
        return String(out)
    }

    private func readJSONObject(from url: URL, allowJSONC: Bool) throws -> [String: Any] {
        let data: Data
        do {
            data = try Data(contentsOf: url)
        } catch {
            throw ClientConnectError.fileOperationFailed(
                "Unable to read config file (\(url.path)): \(error.localizedDescription)"
            )
        }
        guard let text = String(data: data, encoding: .utf8) else {
            throw ClientConnectError.invalidJSON(url.path)
        }
        if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return [:]
        }
        let cleaned = allowJSONC ? Self.stripJSONC(text) : text
        guard let cleanedData = cleaned.data(using: .utf8) else {
            throw ClientConnectError.invalidJSON(url.path)
        }
        do {
            guard let parsed = try JSONSerialization.jsonObject(with: cleanedData) as? [String: Any] else {
                throw ClientConnectError.invalidJSON(url.path)
            }
            return parsed
        } catch let err as ClientConnectError {
            throw err
        } catch {
            throw ClientConnectError.invalidJSON(url.path)
        }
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
