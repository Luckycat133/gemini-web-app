import Foundation

extension ClientConnectService {

    func claudeSnippet(root: String, key: String) -> String {
        """
        {
          "env": {
            "ANTHROPIC_BASE_URL": "\(Self.escapeJSON(root))",
            "ANTHROPIC_API_KEY": "\(Self.escapeJSON(key))"
          }
        }
        """
    }

    func detectClaudeCode(root: String, key: String, model: String) -> ConnectClientStatus {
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

    func configureClaudeCode(root: String, key: String) throws -> String {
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

    func removeClaudeCode(matchingGatewayRoot: String?) throws -> String {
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

    func openCodeSnippet(root: String, key: String) -> String {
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

    func detectOpenCode(root: String, key: String, model: String) -> ConnectClientStatus {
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

    func configureOpenCode(root: String, key: String) throws -> String {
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

    func removeOpenCode() throws -> String {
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
}
