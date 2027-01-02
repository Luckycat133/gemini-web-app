import Foundation

extension ClientConnectService {
    static let zedProviderKey = "Gemini Web Studio"

    private func mutateJSONConfig(
        at url: URL, allowJSONC: Bool, createIfMissing: Bool = true,
        _ transform: (inout [String: Any]) -> Bool
    ) throws -> Bool {
        let exists = FileManager.default.fileExists(atPath: url.path)
        guard exists || createIfMissing else { return false }
        if createIfMissing { try ensureParentDir(for: url) }
        var rootObj = exists ? try readJSONObject(from: url, allowJSONC: allowJSONC) : [:]
        guard transform(&rootObj) else { return false }
        if exists { try createBackupOnce(for: url) }
        try writeJSONAtomically(rootObj, to: url)
        return true
    }

    // MARK: - Claude Code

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
        var configured = false, matchesGateway = false
        if exists,
           let env = (try? readJSONObject(from: url, allowJSONC: false))?["env"] as? [String: Any],
           let configuredURL = env["ANTHROPIC_BASE_URL"] as? String,
           !configuredURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let norm = normalizedBaseURL(configuredURL)
            if norm == root || Self.isLoopbackGatewayURL(configuredURL) {
                configured = true
                matchesGateway = (norm == root)
            }
        }
        return ConnectClientStatus(
            id: .claudeCode, name: "Claude Code", configPath: url.path, supportsOneClick: true,
            configFileExists: exists, isConfigured: configured, matchesCurrentGateway: matchesGateway,
            launchCommand: "ANTHROPIC_BASE_URL=\(Self.shellQuote(root)) ANTHROPIC_API_KEY=\(Self.shellQuote(key)) claude --model \(Self.shellQuote(model))",
            snippet: claudeSnippet(root: root, key: key), snippetTitle: "~/.claude/settings.json"
        )
    }

    func configureClaudeCode(root: String, key: String) throws -> String {
        let url = configFileURL(for: .claudeCode)!
        _ = try mutateJSONConfig(at: url, allowJSONC: false) { rootObj in
            var env = (rootObj["env"] as? [String: Any]) ?? [:]
            env["ANTHROPIC_BASE_URL"] = root
            env["ANTHROPIC_API_KEY"] = key
            rootObj["env"] = env
            return true
        }
        return "Configured Claude Code gateway env in \(url.path)."
    }

    func removeClaudeCode(matchingGatewayRoot: String?) throws -> String {
        let url = configFileURL(for: .claudeCode)!
        guard FileManager.default.fileExists(atPath: url.path) else { return "No Claude Code settings found at \(url.path)." }
        let removed = try mutateJSONConfig(at: url, allowJSONC: false, createIfMissing: false) { rootObj in
            guard var env = rootObj["env"] as? [String: Any],
                  let configuredURL = env["ANTHROPIC_BASE_URL"] as? String,
                  Self.isLoopbackGatewayURL(configuredURL) || (matchingGatewayRoot != nil && normalizedBaseURL(configuredURL) == matchingGatewayRoot)
            else { return false }
            env.removeValue(forKey: "ANTHROPIC_BASE_URL")
            env.removeValue(forKey: "ANTHROPIC_API_KEY")
            if env.isEmpty { rootObj.removeValue(forKey: "env") } else { rootObj["env"] = env }
            return true
        }
        return removed ? "Removed local gateway env from Claude Code settings." : "No local gateway env entries found in Claude Code settings."
    }

    // MARK: - OpenCode

    private func openCodeProviderDict(root: String, key: String, v2: Bool) -> [String: Any] {
        let limit = ["context": 1_048_576, "output": 65_536]
        let models = Dictionary(uniqueKeysWithValues: Self.modelDisplayList.map { ($0.id, v2 ? ["name": $0.name, "limit": limit] as [String: Any] : ["name": $0.name]) })
        return v2
            ? ["name": "Gemini Web Studio", "settings": ["baseURL": "\(root)/v1", "apiKey": key], "models": models]
            : ["npm": "@ai-sdk/openai-compatible", "name": "Gemini Web Studio", "options": ["baseURL": "\(root)/v1", "apiKey": key], "models": models]
    }

    func openCodeSnippet(root: String, key: String) -> String {
        let models = Self.modelDisplayList.map {
            "        \"\($0.id)\": { \"name\": \"\($0.name)\", \"limit\": { \"context\": 1048576, \"output\": 65536 } }"
        }.joined(separator: ",\n")
        return """
        {
          "providers": {
            "gemini-web": {
              "name": "Gemini Web Studio",
              "settings": {
                "baseURL": "\(Self.escapeJSON("\(root)/v1"))",
                "apiKey": "\(Self.escapeJSON(key))"
              },
              "models": {
        \(models)
              }
            }
          }
        }
        """
    }

    private func openCodeBaseURL(from entry: [String: Any]) -> String? {
        ((entry["settings"] as? [String: Any])?["baseURL"] as? String)
            ?? ((entry["options"] as? [String: Any])?["baseURL"] as? String)
    }

    func detectOpenCode(root: String, key: String, model: String) -> ConnectClientStatus {
        let url = configFileURL(for: .openCode)!
        let exists = FileManager.default.fileExists(atPath: url.path)
        var configured = false, matchesGateway = false
        if exists, let json = try? readJSONObject(from: url, allowJSONC: true) {
            let v2 = (json["providers"] as? [String: Any])?["gemini-web"] as? [String: Any]
            let v1 = (json["provider"] as? [String: Any])?["gemini-web"] as? [String: Any]
            if let entry = v2 ?? v1 {
                configured = true
                if let base = openCodeBaseURL(from: entry) {
                    let v2OK = v2.flatMap(openCodeBaseURL).map { normalizedBaseURL($0) == root } ?? true
                    let v1OK = v1.flatMap(openCodeBaseURL).map { normalizedBaseURL($0) == root } ?? true
                    matchesGateway = (normalizedBaseURL(base) == root) && v2OK && v1OK
                }
            }
        }
        return ConnectClientStatus(
            id: .openCode, name: "OpenCode", configPath: url.path, supportsOneClick: true,
            configFileExists: exists, isConfigured: configured, matchesCurrentGateway: matchesGateway,
            launchCommand: "opencode -m \(Self.shellQuote("gemini-web/\(model)"))",
            snippet: openCodeSnippet(root: root, key: key), snippetTitle: "~/.config/opencode/opencode.json"
        )
    }

    func configureOpenCode(root: String, key: String) throws -> String {
        let url = configFileURL(for: .openCode)!
        _ = try mutateJSONConfig(at: url, allowJSONC: true) { rootObj in
            var v2 = (rootObj["providers"] as? [String: Any]) ?? [:]
            v2["gemini-web"] = openCodeProviderDict(root: root, key: key, v2: true)
            rootObj["providers"] = v2
            if var v1 = rootObj["provider"] as? [String: Any] {
                v1["gemini-web"] = openCodeProviderDict(root: root, key: key, v2: false)
                rootObj["provider"] = v1
            }
            return true
        }
        return "Configured OpenCode provider in \(url.path)."
    }

    func removeOpenCode() throws -> String {
        let url = configFileURL(for: .openCode)!
        guard FileManager.default.fileExists(atPath: url.path) else { return "No OpenCode config found at \(url.path)." }
        let removed = try mutateJSONConfig(at: url, allowJSONC: true, createIfMissing: false) { rootObj in
            var changed = false
            for key in ["providers", "provider"] {
                if var dict = rootObj[key] as? [String: Any], dict.removeValue(forKey: "gemini-web") != nil {
                    rootObj[key] = dict
                    changed = true
                }
            }
            return changed
        }
        return removed ? "Removed gemini-web provider from OpenCode config." : "No gemini-web provider found in OpenCode config."
    }

    // MARK: - Zed & Manual Guides

    private func zedSnippet(root: String) -> String {
        let rows = [Self.modelDisplayList[2], Self.modelDisplayList[1], Self.modelDisplayList[3], Self.modelDisplayList[0]].map {
            "          { \"name\": \"\($0.id)\", \"display_name\": \"\($0.name)\", \"max_tokens\": 1048576 }"
        }.joined(separator: ",\n")
        return "{\n  \"language_models\": {\n    \"openai_compatible\": {\n      \"Gemini Web Studio\": {\n        \"api_url\": \"\(Self.escapeJSON("\(root)/v1"))\",\n        \"available_models\": [\n\(rows)\n        ]\n      }\n    }\n  }\n}"
    }

    func detectZed(root: String, model: String) -> ConnectClientStatus {
        let url = configFileURL(for: .zed)!
        let exists = FileManager.default.fileExists(atPath: url.path)
        var configured = false, matchesGateway = false
        if exists,
           let entry = (((try? readJSONObject(from: url, allowJSONC: true))?["language_models"] as? [String: Any])?["openai_compatible"] as? [String: Any])?[Self.zedProviderKey] as? [String: Any] {
            configured = true
            matchesGateway = (entry["api_url"] as? String).map { normalizedBaseURL($0) == root } ?? false
        }
        return ConnectClientStatus(
            id: .zed, name: "Zed", configPath: url.path, supportsOneClick: true,
            configFileExists: exists, isConfigured: configured, matchesCurrentGateway: matchesGateway,
            launchCommand: curlResponsesTestCommand(baseURL: root, apiKey: "", model: model),
            snippet: zedSnippet(root: root), snippetTitle: "~/.config/zed/settings.json"
        )
    }

    func configureZed(root: String) throws -> String {
        let url = configFileURL(for: .zed)!
        _ = try mutateJSONConfig(at: url, allowJSONC: true) { rootObj in
            var lms = (rootObj["language_models"] as? [String: Any]) ?? [:]
            var compat = (lms["openai_compatible"] as? [String: Any]) ?? [:]
            let ordered = [Self.modelDisplayList[2], Self.modelDisplayList[1], Self.modelDisplayList[3], Self.modelDisplayList[0]]
            compat[Self.zedProviderKey] = [
                "api_url": "\(root)/v1",
                "available_models": ordered.map { ["name": $0.id, "display_name": $0.name, "max_tokens": 1_048_576] },
            ]
            lms["openai_compatible"] = compat
            rootObj["language_models"] = lms
            return true
        }
        return "Configured Zed OpenAI-compatible provider in \(url.path)."
    }

    func removeZed() throws -> String {
        let url = configFileURL(for: .zed)!
        guard FileManager.default.fileExists(atPath: url.path) else { return "No Zed settings found at \(url.path)." }
        let removed = try mutateJSONConfig(at: url, allowJSONC: true, createIfMissing: false) { rootObj in
            guard var lms = rootObj["language_models"] as? [String: Any],
                  var compat = lms["openai_compatible"] as? [String: Any],
                  compat.removeValue(forKey: Self.zedProviderKey) != nil else { return false }
            lms["openai_compatible"] = compat
            rootObj["language_models"] = lms
            return true
        }
        return removed ? "Removed Gemini Web Studio provider from Zed settings." : "No Gemini Web Studio provider found in Zed settings."
    }

    private func manualGuide(id: ConnectClientID, launchCommand: String, snippet: String, title: String) -> ConnectClientStatus {
        ConnectClientStatus(
            id: id, name: id.displayName, configPath: nil, supportsOneClick: false,
            configFileExists: false, isConfigured: false, matchesCurrentGateway: false,
            launchCommand: launchCommand, snippet: snippet, snippetTitle: title
        )
    }

    func hermesGuide(root: String, key: String, model: String) -> ConnectClientStatus {
        let base = Self.shellQuote("\(root)/v1"), qKey = Self.shellQuote(key), qModel = Self.shellQuote(model)
        return manualGuide(
            id: .hermes,
            launchCommand: "OPENAI_BASE_URL=\(base) OPENAI_API_KEY=\(qKey) hermes chat --oneshot -m \(qModel)",
            snippet: "# Hermes Agent (OpenAI-compatible endpoint)\nexport OPENAI_BASE_URL=\(base)\nexport OPENAI_API_KEY=\(qKey)\nhermes chat -m \(qModel)",
            title: "Hermes Agent CLI Env & Command"
        )
    }

    func cursorGuide(root: String, key: String, model: String) -> ConnectClientStatus {
        manualGuide(
            id: .cursor, launchCommand: curlResponsesTestCommand(baseURL: root, apiKey: key, model: model),
            snippet: "Settings → Models → OpenAI API Key\nOverride OpenAI Base URL: \(root)/v1\nAPI Key: \(key)\nCustom Model ID: \(model)",
            title: "Cursor OpenAI-Compatible Base URL Settings"
        )
    }

    func clineGuide(root: String, key: String, model: String) -> ConnectClientStatus {
        manualGuide(
            id: .cline, launchCommand: curlResponsesTestCommand(baseURL: root, apiKey: key, model: model),
            snippet: "API Provider: OpenAI Compatible\nBase URL: \(root)/v1\nAPI Key: \(key)\nModel ID: \(model)",
            title: "Cline OpenAI Compatible Settings"
        )
    }

    func genericOpenAIGuide(root: String, key: String, model: String) -> ConnectClientStatus {
        manualGuide(
            id: .genericOpenAI, launchCommand: curlResponsesTestCommand(baseURL: root, apiKey: key, model: model),
            snippet: "OpenAI / Responses Base URL: \(root)/v1\nAnthropic Base URL: \(root)\nAPI Key: \(key)\nModel: \(model)\nSupported Paths: /v1/responses, /responses, /v1/chat/completions, /v1/messages, /v1/models",
            title: "Universal OpenAI / Responses / Anthropic Fields"
        )
    }
}
