import Foundation

extension ModuleManager {
    struct MCPClientSpec {
        let id, name, format, rootKey: String
        let url: URL
    }

    private func resolveAntigravityConfigURL() -> URL {
        let preferred = homeDirectory.appendingPathComponent(".gemini/config/mcp_config.json")
        if FileManager.default.fileExists(atPath: preferred.path) { return preferred }
        let fallback = homeDirectory.appendingPathComponent(".gemini/antigravity/mcp_config.json")
        return FileManager.default.fileExists(atPath: fallback.path) ? fallback : preferred
    }

    func codexHomeDirectory() -> URL {
        if let raw = environment["CODEX_HOME"]?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty {
            if raw == "~" { return homeDirectory }
            if raw.hasPrefix("~/") { return homeDirectory.appendingPathComponent(String(raw.dropFirst(2)), isDirectory: true) }
            return URL(fileURLWithPath: raw, isDirectory: true)
        }
        return homeDirectory.appendingPathComponent(".codex", isDirectory: true)
    }

    func mcpClientSpecs() -> [MCPClientSpec] {
        [
            MCPClientSpec(id: "claude-code", name: "Claude Code", format: "json", rootKey: "mcpServers", url: homeDirectory.appendingPathComponent(".claude.json")),
            MCPClientSpec(id: "claude-desktop", name: "Claude Desktop", format: "json", rootKey: "mcpServers", url: homeDirectory.appendingPathComponent("Library/Application Support/Claude/claude_desktop_config.json")),
            MCPClientSpec(id: "codex", name: "Codex", format: "toml", rootKey: "", url: codexHomeDirectory().appendingPathComponent("config.toml")),
            MCPClientSpec(id: "antigravity", name: "Antigravity", format: "json", rootKey: "mcpServers", url: resolveAntigravityConfigURL()),
            MCPClientSpec(id: "opencode", name: "OpenCode", format: "json", rootKey: "mcp", url: homeDirectory.appendingPathComponent(".config/opencode/opencode.json")),
            MCPClientSpec(id: "zed", name: "Zed", format: "json", rootKey: "context_servers", url: homeDirectory.appendingPathComponent(".config/zed/settings.json")),
            MCPClientSpec(id: "copilot", name: "GitHub Copilot", format: "json", rootKey: "mcpServers", url: homeDirectory.appendingPathComponent(".copilot/mcp-config.json")),
            MCPClientSpec(id: "hermes", name: "Hermes Agent", format: "json", rootKey: "mcpServers", url: homeDirectory.appendingPathComponent(".hermes/mcp.json")),
            MCPClientSpec(id: "cline", name: "Cline", format: "json", rootKey: "mcpServers", url: homeDirectory.appendingPathComponent("Library/Application Support/Code/User/globalStorage/saoudrizwan.claude-dev/settings/cline_mcp_settings.json")),
            MCPClientSpec(id: "cursor", name: "Cursor", format: "json", rootKey: "mcpServers", url: homeDirectory.appendingPathComponent(".cursor/mcp.json")),
            MCPClientSpec(id: "windsurf", name: "Windsurf", format: "json", rootKey: "mcpServers", url: homeDirectory.appendingPathComponent(".codeium/windsurf/mcp_config.json")),
        ]
    }

    public func detectMCPClients() -> [MCPClientRegistration] {
        mcpClientSpecs().map { spec in
            let detected = FileManager.default.fileExists(atPath: spec.url.path)
            return MCPClientRegistration(
                id: spec.id, name: spec.name, configPath: spec.url.path,
                detected: detected, registered: detected && isRegistered(spec: spec), format: spec.format
            )
        } + [detectAgyCLIMCPClient()]
    }

    public func mcpConfigSnippet() -> String {
        "{\n  \"mcpServers\": {\n    \"gemini-web-mcp\": {\n      \"command\": \"\(binaryURL(for: .mcp).path)\",\n      \"args\": []\n    }\n  }\n}"
    }

    static func isGeminiWebMCPEntry(key: String, value: Any) -> Bool {
        let lowKey = key.lowercased()
        if lowKey == "gemini-web-mcp" || lowKey == "gemini-web" { return true }
        guard let d = value as? [String: Any] else { return false }
        return (d["command"] as? String)?.lowercased().contains("gemini-web-mcp") == true
            || (d["command"] as? [String])?.contains(where: { $0.lowercased().contains("gemini-web-mcp") }) == true
            || (d["args"] as? [String])?.contains(where: { $0.lowercased().contains("gemini-web-mcp") }) == true
            || ((d["command"] as? [String: Any])?["path"] as? String)?.lowercased().contains("gemini-web-mcp") == true
    }

    func isRegistered(spec: MCPClientSpec) -> Bool {
        guard let data = try? Data(contentsOf: spec.url) else { return false }
        if spec.format == "toml" { return String(data: data, encoding: .utf8)?.contains("gemini-web-mcp") ?? false }
        guard let table = ((try? JSONSerialization.jsonObject(with: data)) as? [String: Any])?[spec.rootKey] as? [String: Any] else { return false }
        return table.contains { Self.isGeminiWebMCPEntry(key: $0.key, value: $0.value) }
    }

    @discardableResult
    public func registerMCPClient(id: String) throws -> String {
        let bin = binaryURL(for: .mcp)
        guard FileManager.default.isExecutableFile(atPath: bin.path) else { throw ModuleManagerError.binaryNotFound(.mcp, bin.path) }
        if id == Self.agyCLIClientID {
            try registerAgyCLIMCP(binPath: bin.path)
            return "Registered gemini-web-mcp in Antigravity CLI (agy)."
        }
        guard let spec = mcpClientSpecs().first(where: { $0.id == id }) else { throw ModuleManagerError.commandFailed("Unknown MCP client: \(id)") }
        try registerSpec(spec, binPath: bin.path)
        return "Registered gemini-web-mcp in \(spec.name)."
    }

    @discardableResult
    public func unregisterMCPClient(id: String) throws -> String {
        if id == Self.agyCLIClientID {
            try unregisterAgyCLIMCP()
            return "Unregistered gemini-web-mcp from Antigravity CLI (agy)."
        }
        guard let spec = mcpClientSpecs().first(where: { $0.id == id }) else { throw ModuleManagerError.commandFailed("Unknown MCP client: \(id)") }
        try unregisterSpec(spec)
        return "Unregistered gemini-web-mcp from \(spec.name)."
    }

    private func backupOnce(resolvedURL: URL, data: Data) throws {
        let backup = resolvedURL.appendingPathExtension("bak")
        if !FileManager.default.fileExists(atPath: backup.path) { try SecureFileIO.writeAtomicPrivateFile(data, to: backup) }
    }

    private func mutatePrivateJSON(at url: URL, createIfMissing: Bool, _ mutate: (inout [String: Any]) -> Void) throws -> URL {
        let resolved = url.resolvingSymlinksInPath()
        let exists = FileManager.default.fileExists(atPath: resolved.path)
        guard exists || createIfMissing else { return resolved }
        if createIfMissing { try FileManager.default.createDirectory(at: resolved.deletingLastPathComponent(), withIntermediateDirectories: true) }
        var root: [String: Any] = [:]
        if exists {
            let existing = try SecureFileIO.readRegularFileNoFollow(resolved)
            guard let parsed = (try? JSONSerialization.jsonObject(with: existing)) as? [String: Any] else {
                throw ModuleManagerError.commandFailed("Invalid JSON object in \(resolved.lastPathComponent)")
            }
            root = parsed
            try backupOnce(resolvedURL: resolved, data: existing)
        }
        mutate(&root)
        try SecureFileIO.writeAtomicPrivateFile(try JSONSerialization.data(withJSONObject: root, options: [.prettyPrinted, .sortedKeys]), to: resolved)
        return resolved
    }

    @discardableResult
    public func registerMCPAtCustomPath(_ path: String) throws -> String {
        let trimmed = path.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw ModuleManagerError.commandFailed("Custom MCP config path cannot be empty.") }
        let bin = binaryURL(for: .mcp)
        guard FileManager.default.isExecutableFile(atPath: bin.path) else { throw ModuleManagerError.binaryNotFound(.mcp, bin.path) }
        let resolved = try mutatePrivateJSON(at: URL(fileURLWithPath: trimmed), createIfMissing: true) { root in
            var servers = (root["mcpServers"] as? [String: Any]) ?? [:]
            servers["gemini-web-mcp"] = ["command": bin.path, "args": []]
            root["mcpServers"] = servers
        }
        return "Registered gemini-web-mcp in \(resolved.path)."
    }

    func registerSpec(_ spec: MCPClientSpec, binPath: String) throws {
        if spec.format == "toml" {
            let resolved = spec.url.resolvingSymlinksInPath()
            try FileManager.default.createDirectory(at: resolved.deletingLastPathComponent(), withIntermediateDirectories: true)
            var existing = ""
            if FileManager.default.fileExists(atPath: resolved.path) {
                let data = try SecureFileIO.readRegularFileNoFollow(resolved)
                guard let text = String(data: data, encoding: .utf8) else { throw ModuleManagerError.commandFailed("Invalid UTF-8 in \(resolved.lastPathComponent)") }
                existing = text
                try backupOnce(resolvedURL: resolved, data: data)
            }
            let cleaned = ClientConnectService.removeTOMLSection(from: existing, table: "mcp_servers", key: "gemini-web-mcp").trimmingCharacters(in: .newlines)
            let block = "[mcp_servers.gemini-web-mcp]\ncommand = \"\(ClientConnectService.escapeTOML(binPath))\"\nargs = []\nstartup_timeout_sec = 60"
            try SecureFileIO.writeAtomicPrivateFile(Data((cleaned.isEmpty ? "\(block)\n" : "\(cleaned)\n\n\(block)\n").utf8), to: resolved)
            return
        }
        let payload: [String: Any] = switch spec.id {
        case "opencode": ["type": "local", "command": [binPath]]
        case "zed": ["command": ["path": binPath, "args": []]]
        case "copilot": ["type": "local", "command": binPath, "args": [], "tools": ["*"], "timeout": 30000]
        default: ["command": binPath, "args": []]
        }
        _ = try mutatePrivateJSON(at: spec.url, createIfMissing: true) { root in
            var table = (root[spec.rootKey] as? [String: Any]) ?? [:]
            table["gemini-web-mcp"] = payload
            root[spec.rootKey] = table
        }
    }

    func unregisterSpec(_ spec: MCPClientSpec) throws {
        let resolved = spec.url.resolvingSymlinksInPath()
        guard FileManager.default.fileExists(atPath: resolved.path) else { return }
        if spec.format == "toml" {
            let existing = try SecureFileIO.readRegularFileNoFollow(resolved)
            guard let text = String(data: existing, encoding: .utf8) else { throw ModuleManagerError.commandFailed("Invalid UTF-8 in \(resolved.lastPathComponent)") }
            try backupOnce(resolvedURL: resolved, data: existing)
            let updated = ClientConnectService.removeTOMLSection(from: text, table: "mcp_servers", key: "gemini-web-mcp").trimmingCharacters(in: .newlines)
            try SecureFileIO.writeAtomicPrivateFile(Data((updated.isEmpty ? "" : "\(updated)\n").utf8), to: resolved)
            return
        }
        _ = try mutatePrivateJSON(at: spec.url, createIfMissing: false) { root in
            guard var table = root[spec.rootKey] as? [String: Any] else { return }
            for key in table.keys where Self.isGeminiWebMCPEntry(key: key, value: table[key] as Any) { table.removeValue(forKey: key) }
            root[spec.rootKey] = table
        }
    }

    func performMCPAction(_ action: ModuleAction) throws -> String {
        let bin = binaryURL(for: .mcp)
        let specs = mcpClientSpecs().filter { FileManager.default.fileExists(atPath: $0.url.path) }
        switch action {
        case .install:
            guard FileManager.default.isExecutableFile(atPath: bin.path) else { throw ModuleManagerError.binaryNotFound(.mcp, bin.path) }
            guard !specs.isEmpty else {
                throw ModuleManagerError.commandFailed("No supported MCP client config files detected (Claude Code, Claude Desktop, Codex, Antigravity, OpenCode, Zed, GitHub Copilot, Hermes Agent, Cline, Cursor, Windsurf). Use \"View JSON Snippet\" to configure manually.")
            }
            var updated = 0, already = 0, errors: [String] = []
            for spec in specs {
                if isRegistered(spec: spec) { already += 1; continue }
                do { try registerSpec(spec, binPath: bin.path); updated += 1 }
                catch { errors.append("\(spec.name): \(error.localizedDescription)") }
            }
            if updated > 0 {
                return errors.isEmpty ? "Registered gemini-web-mcp in \(updated) MCP client(s)."
                    : "Registered gemini-web-mcp in \(updated) MCP client(s); skipped \(errors.count) with errors (\(errors.joined(separator: "; ")))."
            }
            if !errors.isEmpty { throw ModuleManagerError.commandFailed("Failed to register gemini-web-mcp due to client config errors: \(errors.joined(separator: "; "))") }
            return "gemini-web-mcp is already registered in all \(already) detected MCP client(s)."
        case .uninstall:
            guard !specs.isEmpty else { return "No supported MCP client config files detected." }
            var removed = 0, errors: [String] = []
            for spec in specs where isRegistered(spec: spec) {
                do { try unregisterSpec(spec); removed += 1 }
                catch { errors.append("\(spec.name): \(error.localizedDescription)") }
            }
            if removed > 0 {
                return errors.isEmpty ? "Unregistered gemini-web-mcp from \(removed) MCP client(s)."
                    : "Unregistered gemini-web-mcp from \(removed) MCP client(s); skipped \(errors.count) with errors (\(errors.joined(separator: "; ")))."
            }
            if !errors.isEmpty { throw ModuleManagerError.commandFailed("Failed to inspect MCP client config: \(errors.joined(separator: "; "))") }
            return "No gemini-web-mcp entries found in detected MCP clients."
        case .start, .stop, .restart:
            return "MCP Server runs on-demand over stdio when invoked by your AI client."
        }
    }
}
