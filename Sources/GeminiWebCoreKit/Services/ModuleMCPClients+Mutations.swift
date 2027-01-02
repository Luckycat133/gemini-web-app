import Foundation

extension ModuleManager {
    private func resolvedTargetURL(_ url: URL) -> URL {
        url.resolvingSymlinksInPath()
    }

    private func backupOnceIfNeeded(resolvedURL: URL, data: Data) throws {
        let backup = resolvedURL.appendingPathExtension("bak")
        if !FileManager.default.fileExists(atPath: backup.path) {
            try SecureFileIO.writeAtomicPrivateFile(data, to: backup)
        }
    }

    @discardableResult
    public func registerMCPAtCustomPath(_ path: String) throws -> String {
        let trimmed = path.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw ModuleManagerError.commandFailed("Custom MCP config path cannot be empty.")
        }
        let bin = binaryURL(for: .mcp)
        guard FileManager.default.isExecutableFile(atPath: bin.path) else {
            throw ModuleManagerError.binaryNotFound(.mcp, bin.path)
        }
        let url = URL(fileURLWithPath: trimmed)
        let resolved = resolvedTargetURL(url)
        try FileManager.default.createDirectory(at: resolved.deletingLastPathComponent(), withIntermediateDirectories: true)

        var root: [String: Any] = [:]
        if FileManager.default.fileExists(atPath: resolved.path) {
            let existing = try SecureFileIO.readRegularFileNoFollow(resolved)
            guard let parsed = (try? JSONSerialization.jsonObject(with: existing)) as? [String: Any] else {
                throw ModuleManagerError.commandFailed("Invalid JSON object in \(resolved.lastPathComponent)")
            }
            root = parsed
            try backupOnceIfNeeded(resolvedURL: resolved, data: existing)
        }
        var servers = (root["mcpServers"] as? [String: Any]) ?? [:]
        servers["gemini-web-mcp"] = ["command": bin.path, "args": []]
        root["mcpServers"] = servers
        let out = try JSONSerialization.data(withJSONObject: root, options: [.prettyPrinted, .sortedKeys])
        try SecureFileIO.writeAtomicPrivateFile(out, to: resolved)
        return "Registered gemini-web-mcp in \(resolved.path)."
    }

    func registerSpec(_ spec: MCPClientSpec, binPath: String) throws {
        let resolved = resolvedTargetURL(spec.url)
        try FileManager.default.createDirectory(at: resolved.deletingLastPathComponent(), withIntermediateDirectories: true)

        if spec.format == "toml" {
            var existing = ""
            if FileManager.default.fileExists(atPath: resolved.path) {
                let data = try SecureFileIO.readRegularFileNoFollow(resolved)
                guard let text = String(data: data, encoding: .utf8) else {
                    throw ModuleManagerError.commandFailed("Invalid UTF-8 in \(resolved.lastPathComponent)")
                }
                existing = text
                try backupOnceIfNeeded(resolvedURL: resolved, data: data)
            }
            let cleaned = ClientConnectService.removeTOMLSection(from: existing, table: "mcp_servers", key: "gemini-web-mcp")
                .trimmingCharacters(in: .newlines)
            let escapedBin = ClientConnectService.escapeTOML(binPath)
            let block = """
            [mcp_servers.gemini-web-mcp]
            command = "\(escapedBin)"
            args = []
            startup_timeout_sec = 60
            """
            let finalText = cleaned.isEmpty ? "\(block)\n" : "\(cleaned)\n\n\(block)\n"
            try SecureFileIO.writeAtomicPrivateFile(Data(finalText.utf8), to: resolved)
            return
        }

        var root: [String: Any] = [:]
        if FileManager.default.fileExists(atPath: resolved.path) {
            let existing = try SecureFileIO.readRegularFileNoFollow(resolved)
            guard let parsed = (try? JSONSerialization.jsonObject(with: existing)) as? [String: Any] else {
                throw ModuleManagerError.commandFailed("Invalid JSON object in \(resolved.lastPathComponent)")
            }
            root = parsed
            try backupOnceIfNeeded(resolvedURL: resolved, data: existing)
        }

        switch spec.id {
        case "opencode":
            var mcp = (root["mcp"] as? [String: Any]) ?? [:]
            mcp["gemini-web-mcp"] = ["type": "local", "command": [binPath]]
            root["mcp"] = mcp
        case "zed":
            var servers = (root["context_servers"] as? [String: Any]) ?? [:]
            servers["gemini-web-mcp"] = ["command": ["path": binPath, "args": []]]
            root["context_servers"] = servers
        case "copilot":
            var servers = (root["mcpServers"] as? [String: Any]) ?? [:]
            servers["gemini-web-mcp"] = [
                "type": "local",
                "command": binPath,
                "args": [],
                "tools": ["*"],
                "timeout": 30000,
            ]
            root["mcpServers"] = servers
        default:
            var servers = (root["mcpServers"] as? [String: Any]) ?? [:]
            servers["gemini-web-mcp"] = ["command": binPath, "args": []]
            root["mcpServers"] = servers
        }

        let out = try JSONSerialization.data(withJSONObject: root, options: [.prettyPrinted, .sortedKeys])
        try SecureFileIO.writeAtomicPrivateFile(out, to: resolved)
    }

    func unregisterSpec(_ spec: MCPClientSpec) throws {
        let resolved = resolvedTargetURL(spec.url)
        guard FileManager.default.fileExists(atPath: resolved.path) else {
            return
        }
        let existing = try SecureFileIO.readRegularFileNoFollow(resolved)

        if spec.format == "toml" {
            guard let text = String(data: existing, encoding: .utf8) else {
                throw ModuleManagerError.commandFailed("Invalid UTF-8 in \(resolved.lastPathComponent)")
            }
            try backupOnceIfNeeded(resolvedURL: resolved, data: existing)
            let updated = ClientConnectService.removeTOMLSection(from: text, table: "mcp_servers", key: "gemini-web-mcp")
                .trimmingCharacters(in: .newlines)
            let finalText = updated.isEmpty ? "" : "\(updated)\n"
            try SecureFileIO.writeAtomicPrivateFile(Data(finalText.utf8), to: resolved)
            return
        }

        guard var root = (try? JSONSerialization.jsonObject(with: existing)) as? [String: Any] else {
            throw ModuleManagerError.commandFailed("Invalid JSON object in \(resolved.lastPathComponent)")
        }
        try backupOnceIfNeeded(resolvedURL: resolved, data: existing)

        switch spec.id {
        case "opencode":
            if var mcp = root["mcp"] as? [String: Any] {
                let keys = mcp.compactMap { Self.isGeminiWebMCPEntry(key: $0.key, value: $0.value) ? $0.key : nil }
                for k in keys { mcp.removeValue(forKey: k) }
                root["mcp"] = mcp
            }
        case "zed":
            if var servers = root["context_servers"] as? [String: Any] {
                let keys = servers.compactMap { Self.isGeminiWebMCPEntry(key: $0.key, value: $0.value) ? $0.key : nil }
                for k in keys { servers.removeValue(forKey: k) }
                root["context_servers"] = servers
            }
        default:
            if var servers = root["mcpServers"] as? [String: Any] {
                let keys = servers.compactMap { Self.isGeminiWebMCPEntry(key: $0.key, value: $0.value) ? $0.key : nil }
                for k in keys { servers.removeValue(forKey: k) }
                root["mcpServers"] = servers
            }
        }

        let out = try JSONSerialization.data(withJSONObject: root, options: [.prettyPrinted, .sortedKeys])
        try SecureFileIO.writeAtomicPrivateFile(out, to: resolved)
    }

    func performMCPAction(_ action: ModuleAction) throws -> String {
        let bin = binaryURL(for: .mcp)
        let specs = mcpClientSpecs().filter { FileManager.default.fileExists(atPath: $0.url.path) }
        switch action {
        case .install:
            guard FileManager.default.isExecutableFile(atPath: bin.path) else {
                throw ModuleManagerError.binaryNotFound(.mcp, bin.path)
            }
            if specs.isEmpty {
                throw ModuleManagerError.commandFailed(
                    "No supported MCP client config files detected (Claude Code, Claude Desktop, Codex, Antigravity, OpenCode, Zed, GitHub Copilot, Hermes Agent, Cline, Cursor, Windsurf). Use \"View JSON Snippet\" to configure manually."
                )
            }
            var updated = 0
            var alreadyRegistered = 0
            var errors: [String] = []
            for spec in specs {
                if isRegistered(spec: spec) {
                    alreadyRegistered += 1
                    continue
                }
                do {
                    try registerSpec(spec, binPath: bin.path)
                    updated += 1
                } catch {
                    errors.append("\(spec.name): \(error.localizedDescription)")
                }
            }
            if updated > 0 {
                if errors.isEmpty {
                    return "Registered gemini-web-mcp in \(updated) MCP client(s)."
                }
                return "Registered gemini-web-mcp in \(updated) MCP client(s); skipped \(errors.count) with errors (\(errors.joined(separator: "; ")))."
            }
            if !errors.isEmpty {
                throw ModuleManagerError.commandFailed(
                    "Failed to register gemini-web-mcp due to client config errors: \(errors.joined(separator: "; "))"
                )
            }
            return "gemini-web-mcp is already registered in all \(alreadyRegistered) detected MCP client(s)."

        case .uninstall:
            if specs.isEmpty {
                return "No supported MCP client config files detected."
            }
            var removed = 0
            var errors: [String] = []
            for spec in specs {
                guard isRegistered(spec: spec) else { continue }
                do {
                    try unregisterSpec(spec)
                    removed += 1
                } catch {
                    errors.append("\(spec.name): \(error.localizedDescription)")
                }
            }
            if removed > 0 {
                if errors.isEmpty {
                    return "Unregistered gemini-web-mcp from \(removed) MCP client(s)."
                }
                return "Unregistered gemini-web-mcp from \(removed) MCP client(s); skipped \(errors.count) with errors (\(errors.joined(separator: "; ")))."
            }
            if !errors.isEmpty {
                throw ModuleManagerError.commandFailed(
                    "Failed to inspect MCP client config: \(errors.joined(separator: "; "))"
                )
            }
            return "No gemini-web-mcp entries found in detected MCP clients."

        case .start, .stop, .restart:
            return "MCP Server runs on-demand over stdio when invoked by your AI client."
        }
    }
}
