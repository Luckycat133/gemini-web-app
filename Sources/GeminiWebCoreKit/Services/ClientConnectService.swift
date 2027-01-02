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
    public let environment: [String: String]

    public init(
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser,
        environment: [String: String] = ProcessInfo.processInfo.environment
    ) {
        self.homeDirectory = homeDirectory
        self.environment = environment
    }

    public func codexHomeDirectory() -> URL {
        if let raw = environment["CODEX_HOME"]?.trimmingCharacters(in: .whitespacesAndNewlines),
           !raw.isEmpty {
            if raw == "~" {
                return homeDirectory
            }
            if raw.hasPrefix("~/") {
                return homeDirectory.appendingPathComponent(String(raw.dropFirst(2)), isDirectory: true)
            }
            return URL(fileURLWithPath: raw, isDirectory: true)
        }
        return homeDirectory.appendingPathComponent(".codex", isDirectory: true)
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

    func explicitCustomAPIKey(_ raw: String) -> String? {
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
            return codexHomeDirectory().appendingPathComponent("config.toml")
        case .claudeCode:
            return homeDirectory.appendingPathComponent(".claude/settings.json")
        case .openCode:
            return homeDirectory.appendingPathComponent(".config/opencode/opencode.json")
        case .zed:
            return homeDirectory.appendingPathComponent(".config/zed/settings.json")
        case .hermes, .cursor, .cline, .genericOpenAI:
            return nil
        }
    }

    public func codexModelCatalogURL() -> URL {
        codexHomeDirectory().appendingPathComponent("gemini-web-models.json")
    }

    public func codexStandaloneConfigURL() -> URL {
        codexHomeDirectory().appendingPathComponent("gemini-web.config.toml")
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
            hermesGuide(root: root, key: key, model: model),
            cursorGuide(root: root, key: key, model: model),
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
        case .hermes, .cursor, .cline, .genericOpenAI:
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
        case .hermes, .cursor, .cline, .genericOpenAI:
            throw ClientConnectError.unsupportedOneClick(client)
        }
    }

    // MARK: - TOML Top-Level Key Helpers

    static func extractTopLevelTOMLBody(from text: String) -> String {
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

    static func setTopLevelTOMLKey(in text: String, key: String, value: String) -> String {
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

    static func removeTOMLKey(in text: String, key: String) -> String {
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
