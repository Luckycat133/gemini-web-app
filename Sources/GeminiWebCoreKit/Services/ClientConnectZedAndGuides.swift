import Foundation

extension ClientConnectService {
    // MARK: - Zed (~/.config/zed/settings.json)

    static let zedProviderKey = "Gemini Web Studio"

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

    func detectZed(root: String, model: String) -> ConnectClientStatus {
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

    func configureZed(root: String) throws -> String {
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

    func removeZed() throws -> String {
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

    // MARK: - Guided Manual Apps (Hermes Agent, Cursor, Cline & Generic OpenAI/Anthropic)

    func hermesGuide(root: String, key: String, model: String) -> ConnectClientStatus {
        let launchCmd = "OPENAI_BASE_URL=\(Self.shellQuote("\(root)/v1")) OPENAI_API_KEY=\(Self.shellQuote(key)) hermes chat --oneshot -m \(Self.shellQuote(model))"
        let snippet = """
        # Hermes Agent (OpenAI-compatible endpoint)
        export OPENAI_BASE_URL=\(Self.shellQuote("\(root)/v1"))
        export OPENAI_API_KEY=\(Self.shellQuote(key))
        hermes chat -m \(Self.shellQuote(model))
        """
        return ConnectClientStatus(
            id: .hermes,
            name: "Hermes Agent",
            configPath: nil,
            supportsOneClick: false,
            configFileExists: false,
            isConfigured: false,
            matchesCurrentGateway: false,
            launchCommand: launchCmd,
            snippet: snippet,
            snippetTitle: "Hermes Agent CLI Env & Command"
        )
    }

    func cursorGuide(root: String, key: String, model: String) -> ConnectClientStatus {
        let snippet = """
        Settings → Models → OpenAI API Key
        Override OpenAI Base URL: \(root)/v1
        API Key: \(key)
        Custom Model ID: \(model)
        """
        return ConnectClientStatus(
            id: .cursor,
            name: "Cursor",
            configPath: nil,
            supportsOneClick: false,
            configFileExists: false,
            isConfigured: false,
            matchesCurrentGateway: false,
            launchCommand: curlResponsesTestCommand(baseURL: root, apiKey: key, model: model),
            snippet: snippet,
            snippetTitle: "Cursor OpenAI-Compatible Base URL Settings"
        )
    }

    func clineGuide(root: String, key: String, model: String) -> ConnectClientStatus {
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

    func genericOpenAIGuide(root: String, key: String, model: String) -> ConnectClientStatus {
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
}
