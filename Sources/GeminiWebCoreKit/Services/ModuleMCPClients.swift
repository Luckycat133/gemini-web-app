import Foundation

/// MCP client detection and `gemini-web-mcp` registration across mainstream 2026 macOS clients.
extension ModuleManager {
    struct MCPClientSpec {
        let id: String
        let name: String
        let url: URL
        let format: String
        let alwaysDetect: Bool
    }

    private func resolveAntigravityConfigURL() -> URL {
        let preferred = homeDirectory.appendingPathComponent(".gemini/config/mcp_config.json")
        if FileManager.default.fileExists(atPath: preferred.path) {
            return preferred
        }
        let fallback = homeDirectory.appendingPathComponent(".gemini/antigravity/mcp_config.json")
        if FileManager.default.fileExists(atPath: fallback.path) {
            return fallback
        }
        return preferred
    }

    func codexHomeDirectory() -> URL {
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

    func mcpClientSpecs() -> [MCPClientSpec] {
        [
            MCPClientSpec(
                id: "claude-code",
                name: "Claude Code",
                url: homeDirectory.appendingPathComponent(".claude.json"),
                format: "json",
                alwaysDetect: false
            ),
            MCPClientSpec(
                id: "claude-desktop",
                name: "Claude Desktop",
                url: homeDirectory.appendingPathComponent("Library/Application Support/Claude/claude_desktop_config.json"),
                format: "json",
                alwaysDetect: false
            ),
            MCPClientSpec(
                id: "codex",
                name: "Codex",
                url: codexHomeDirectory().appendingPathComponent("config.toml"),
                format: "toml",
                alwaysDetect: false
            ),
            MCPClientSpec(
                id: "antigravity",
                name: "Antigravity",
                url: resolveAntigravityConfigURL(),
                format: "json",
                alwaysDetect: false
            ),
            MCPClientSpec(
                id: "opencode",
                name: "OpenCode",
                url: homeDirectory.appendingPathComponent(".config/opencode/opencode.json"),
                format: "json",
                alwaysDetect: false
            ),
            MCPClientSpec(
                id: "zed",
                name: "Zed",
                url: homeDirectory.appendingPathComponent(".config/zed/settings.json"),
                format: "json",
                alwaysDetect: false
            ),
            MCPClientSpec(
                id: "copilot",
                name: "GitHub Copilot",
                url: homeDirectory.appendingPathComponent(".copilot/mcp-config.json"),
                format: "json",
                alwaysDetect: false
            ),
            MCPClientSpec(
                id: "hermes",
                name: "Hermes Agent",
                url: homeDirectory.appendingPathComponent(".hermes/mcp.json"),
                format: "json",
                alwaysDetect: false
            ),
            MCPClientSpec(
                id: "cline",
                name: "Cline",
                url: homeDirectory.appendingPathComponent("Library/Application Support/Code/User/globalStorage/saoudrizwan.claude-dev/settings/cline_mcp_settings.json"),
                format: "json",
                alwaysDetect: false
            ),
            MCPClientSpec(
                id: "cursor",
                name: "Cursor",
                url: homeDirectory.appendingPathComponent(".cursor/mcp.json"),
                format: "json",
                alwaysDetect: false
            ),
            MCPClientSpec(
                id: "windsurf",
                name: "Windsurf",
                url: homeDirectory.appendingPathComponent(".codeium/windsurf/mcp_config.json"),
                format: "json",
                alwaysDetect: false
            ),
        ]
    }

    public func detectMCPClients() -> [MCPClientRegistration] {
        var clients = mcpClientSpecs().map { spec in
            let detected = FileManager.default.fileExists(atPath: spec.url.path) || spec.alwaysDetect
            let registered = detected ? isRegistered(spec: spec) : false
            return MCPClientRegistration(
                id: spec.id,
                name: spec.name,
                configPath: spec.url.path,
                detected: detected,
                registered: registered,
                format: spec.format
            )
        }
        clients.append(detectAgyCLIMCPClient())
        return clients
    }

    public func mcpConfigSnippet() -> String {
        let binPath = binaryURL(for: .mcp).path
        return """
        {
          "mcpServers": {
            "gemini-web-mcp": {
              "command": "\(binPath)",
              "args": []
            }
          }
        }
        """
    }

    static func isGeminiWebMCPEntry(key: String, value: Any) -> Bool {
        let lowKey = key.lowercased()
        if lowKey == "gemini-web-mcp" || lowKey == "gemini-web" {
            return true
        }
        if let dict = value as? [String: Any] {
            if let cmd = dict["command"] as? String, cmd.lowercased().contains("gemini-web-mcp") {
                return true
            }
            if let cmds = dict["command"] as? [String],
               cmds.contains(where: { $0.lowercased().contains("gemini-web-mcp") }) {
                return true
            }
            if let args = dict["args"] as? [String],
               args.contains(where: { $0.lowercased().contains("gemini-web-mcp") }) {
                return true
            }
            if let cmdObj = dict["command"] as? [String: Any],
               let path = cmdObj["path"] as? String,
               path.lowercased().contains("gemini-web-mcp") {
                return true
            }
        }
        return false
    }

    func isRegistered(spec: MCPClientSpec) -> Bool {
        guard let data = try? Data(contentsOf: spec.url) else { return false }
        if spec.format == "toml" {
            guard let text = String(data: data, encoding: .utf8) else { return false }
            return text.contains("[mcp_servers.gemini-web-mcp]") || text.contains("gemini-web-mcp")
        }
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return false
        }
        switch spec.id {
        case "opencode":
            if let mcp = json["mcp"] as? [String: Any] {
                return mcp.contains { Self.isGeminiWebMCPEntry(key: $0.key, value: $0.value) }
            }
            return false
        case "zed":
            if let servers = json["context_servers"] as? [String: Any] {
                return servers.contains { Self.isGeminiWebMCPEntry(key: $0.key, value: $0.value) }
            }
            return false
        default:
            if let servers = json["mcpServers"] as? [String: Any] {
                return servers.contains { Self.isGeminiWebMCPEntry(key: $0.key, value: $0.value) }
            }
            return false
        }
    }

    @discardableResult
    public func registerMCPClient(id: String) throws -> String {
        let bin = binaryURL(for: .mcp)
        guard FileManager.default.isExecutableFile(atPath: bin.path) else {
            throw ModuleManagerError.binaryNotFound(.mcp, bin.path)
        }
        if id == Self.agyCLIClientID {
            try registerAgyCLIMCP(binPath: bin.path)
            return "Registered gemini-web-mcp in Antigravity CLI (agy)."
        }
        guard let spec = mcpClientSpecs().first(where: { $0.id == id }) else {
            throw ModuleManagerError.commandFailed("Unknown MCP client: \(id)")
        }
        try registerSpec(spec, binPath: bin.path)
        return "Registered gemini-web-mcp in \(spec.name)."
    }

    @discardableResult
    public func unregisterMCPClient(id: String) throws -> String {
        if id == Self.agyCLIClientID {
            try unregisterAgyCLIMCP()
            return "Unregistered gemini-web-mcp from Antigravity CLI (agy)."
        }
        guard let spec = mcpClientSpecs().first(where: { $0.id == id }) else {
            throw ModuleManagerError.commandFailed("Unknown MCP client: \(id)")
        }
        try unregisterSpec(spec)
        return "Unregistered gemini-web-mcp from \(spec.name)."
    }
}
