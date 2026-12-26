import Foundation

/// MCP client detection and `gemini-web-mcp` registration across Claude Code, Claude Desktop, Antigravity, Grok Build, and Devin Desktop.
extension ModuleManager {
    public func detectMCPClients() -> [MCPClientRegistration] {
        let agyCanonical = homeDirectory.appendingPathComponent(".gemini/config/mcp_config.json")
        let agyLegacy = homeDirectory.appendingPathComponent(".gemini/antigravity/mcp_config.json")
        let agyURL = FileManager.default.fileExists(atPath: agyCanonical.path) ? agyCanonical : agyLegacy
        let candidates: [(String, String, URL)] = [
            ("claude-code", "Claude Code", homeDirectory.appendingPathComponent(".claude.json")),
            ("claude-desktop", "Claude Desktop", homeDirectory.appendingPathComponent("Library/Application Support/Claude/claude_desktop_config.json")),
            ("antigravity", "Antigravity", agyURL),
            // Grok Build (formerly Cursor) and Devin Desktop (formerly Windsurf) desktop builds inherit these official MCP JSON paths.
            ("grok-build", "Grok Build", homeDirectory.appendingPathComponent(".cursor/mcp.json")),
            ("devin-desktop", "Devin Desktop", homeDirectory.appendingPathComponent(".codeium/windsurf/mcp_config.json")),
        ]
        return candidates.map { id, name, url in
            let detected = FileManager.default.fileExists(atPath: url.path)
            var registered = false
            if detected,
               let data = try? Data(contentsOf: url),
               let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let servers = json["mcpServers"] as? [String: Any] {
                registered = servers.contains { Self.isGeminiWebMCPEntry(key: $0.key, value: $0.value) }
            }
            return MCPClientRegistration(
                id: id,
                name: name,
                configPath: url.path,
                detected: detected,
                registered: registered
            )
        }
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
            if let args = dict["args"] as? [String],
               args.contains(where: { $0.lowercased().contains("gemini-web-mcp") }) {
                return true
            }
        }
        return false
    }

    private func resolvedMCPConfigURL(for path: String) -> URL {
        let raw = URL(fileURLWithPath: path)
        let resolved = raw.resolvingSymlinksInPath().standardizedFileURL
        let homeRoot = homeDirectory.resolvingSymlinksInPath().standardizedFileURL.path
        let prefix = homeRoot.hasSuffix("/") ? homeRoot : homeRoot + "/"
        return resolved.path.hasPrefix(prefix) ? resolved : raw
    }

    func performMCPAction(_ action: ModuleAction) throws -> String {
        let bin = binaryURL(for: .mcp)
        let clients = detectMCPClients().filter(\.detected)
        switch action {
        case .install:
            guard FileManager.default.isExecutableFile(atPath: bin.path) else {
                throw ModuleManagerError.binaryNotFound(.mcp, bin.path)
            }
            if clients.isEmpty {
                throw ModuleManagerError.commandFailed(
                    "No supported MCP client config files detected (Claude Code, Claude Desktop, Antigravity, Grok Build, Devin Desktop). Use \"View JSON Snippet\" to configure manually."
                )
            }
            var updated = 0
            var alreadyRegistered = 0
            var parseErrors: [String] = []
            for client in clients {
                if client.registered {
                    alreadyRegistered += 1
                    continue
                }
                let url = resolvedMCPConfigURL(for: client.configPath)
                let data: Data
                do {
                    data = try SecureFileIO.readRegularFileNoFollow(url)
                } catch {
                    parseErrors.append("\(client.name): \(error.localizedDescription)")
                    continue
                }
                guard var root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
                    parseErrors.append("\(client.name): invalid JSON object in \(url.lastPathComponent)")
                    continue
                }
                let backup = url.appendingPathExtension("bak")
                if !FileManager.default.fileExists(atPath: backup.path) {
                    try SecureFileIO.writeAtomicPrivateFile(data, to: backup)
                }
                var servers = (root["mcpServers"] as? [String: Any]) ?? [:]
                servers["gemini-web-mcp"] = ["command": bin.path, "args": []]
                root["mcpServers"] = servers
                let out = try JSONSerialization.data(withJSONObject: root, options: [.prettyPrinted, .sortedKeys])
                try SecureFileIO.writeAtomicPrivateFile(out, to: url)
                updated += 1
            }
            if updated > 0 {
                if parseErrors.isEmpty {
                    return "Registered gemini-web-mcp in \(updated) MCP client(s)."
                }
                return "Registered gemini-web-mcp in \(updated) MCP client(s); skipped \(parseErrors.count) with JSON errors (\(parseErrors.joined(separator: "; ")))."
            }
            if !parseErrors.isEmpty {
                throw ModuleManagerError.commandFailed(
                    "Failed to register gemini-web-mcp due to invalid client config JSON: \(parseErrors.joined(separator: "; "))"
                )
            }
            return "gemini-web-mcp is already registered in all \(alreadyRegistered) detected MCP client(s)."

        case .uninstall:
            if clients.isEmpty {
                return "No supported MCP client config files detected."
            }
            var removed = 0
            var parseErrors: [String] = []
            for client in clients {
                let url = resolvedMCPConfigURL(for: client.configPath)
                guard let data = try? SecureFileIO.readRegularFileNoFollow(url) else {
                    parseErrors.append("\(client.name): unable to read \(url.lastPathComponent)")
                    continue
                }
                guard var root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
                    parseErrors.append("\(client.name): invalid JSON object in \(url.lastPathComponent)")
                    continue
                }
                guard var servers = root["mcpServers"] as? [String: Any] else { continue }
                let matchingKeys = servers.compactMap { key, value in
                    Self.isGeminiWebMCPEntry(key: key, value: value) ? key : nil
                }
                guard !matchingKeys.isEmpty else { continue }
                let backup = url.appendingPathExtension("bak")
                if !FileManager.default.fileExists(atPath: backup.path) {
                    try SecureFileIO.writeAtomicPrivateFile(data, to: backup)
                }
                for k in matchingKeys {
                    servers.removeValue(forKey: k)
                }
                root["mcpServers"] = servers
                let out = try JSONSerialization.data(withJSONObject: root, options: [.prettyPrinted, .sortedKeys])
                try SecureFileIO.writeAtomicPrivateFile(out, to: url)
                removed += 1
            }
            if removed > 0 {
                if parseErrors.isEmpty {
                    return "Unregistered gemini-web-mcp from \(removed) MCP client(s)."
                }
                return "Unregistered gemini-web-mcp from \(removed) MCP client(s); skipped \(parseErrors.count) with JSON errors (\(parseErrors.joined(separator: "; ")))."
            }
            if !parseErrors.isEmpty {
                throw ModuleManagerError.commandFailed(
                    "Failed to inspect MCP client config JSON: \(parseErrors.joined(separator: "; "))"
                )
            }
            return "No gemini-web-mcp entries found in detected MCP clients."

        case .start, .stop, .restart:
            return "MCP Server runs on-demand over stdio when invoked by your AI client."
        }
    }
}
