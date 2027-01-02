import Darwin
import Foundation

/// Antigravity CLI (`agy`) MCP detection, registration, unregistration, and tool-cache cleanup.
extension ModuleManager {
    static let agyCLIClientID = "agy-cli"

    public func agyToolCacheDirectory() -> URL {
        homeDirectory.appendingPathComponent(".gemini/antigravity-cli/mcp/gemini-web-mcp", isDirectory: true)
    }

    public func resolvedAgyBinaryPath() -> String? {
        let fm = FileManager.default
        if let override = environment["RAE_AGY_BIN"]?.trimmingCharacters(in: .whitespacesAndNewlines),
           !override.isEmpty {
            if override.contains("/") {
                return fm.isExecutableFile(atPath: override) ? override : nil
            }
            if let found = findExecutableInPath(override) {
                return found
            }
        }
        let localCandidate = binDirectory.appendingPathComponent("agy").path
        if fm.isExecutableFile(atPath: localCandidate) {
            return localCandidate
        }
        if let found = findExecutableInPath("agy") {
            return found
        }
        for dir in ["/opt/homebrew/bin", "/usr/local/bin", homeDirectory.appendingPathComponent(".local/bin").path] {
            let path = URL(fileURLWithPath: dir, isDirectory: true).appendingPathComponent("agy").path
            if fm.isExecutableFile(atPath: path) {
                return path
            }
        }
        return nil
    }

    private func findExecutableInPath(_ name: String) -> String? {
        let fm = FileManager.default
        let rawPath = environment["PATH"] ?? ""
        for entry in rawPath.split(separator: ":") {
            let candidate = URL(fileURLWithPath: String(entry), isDirectory: true).appendingPathComponent(name).path
            if fm.isExecutableFile(atPath: candidate) {
                return candidate
            }
        }
        return nil
    }

    private func runAgyCLI(executable: String, arguments: [String]) -> CommandOutput {
        if let custom = syncCommandRunner {
            return custom(executable, arguments)
        }
        let result = BoundedProcessRunner.runSync(
            executable: executable,
            arguments: arguments,
            environment: environment,
            timeoutSeconds: 8
        )
        return CommandOutput(exitCode: result.exitCode, stdout: result.stdout, stderr: result.stderr)
    }

    func detectAgyCLIMCPClient() -> MCPClientRegistration {
        let cachePath = agyToolCacheDirectory().deletingLastPathComponent().path
        guard let agyPath = resolvedAgyBinaryPath() else {
            return MCPClientRegistration(
                id: Self.agyCLIClientID,
                name: "Antigravity CLI (agy)",
                configPath: cachePath,
                detected: false,
                registered: false,
                format: "cli"
            )
        }
        let output = runAgyCLI(executable: agyPath, arguments: ["mcp", "list"])
        let registered = output.exitCode == 0 && Self.parseAgyMCPListContainsGeminiWeb(output.stdout)
        return MCPClientRegistration(
            id: Self.agyCLIClientID,
            name: "Antigravity CLI (agy)",
            configPath: agyPath,
            detected: true,
            registered: registered,
            format: "cli"
        )
    }

    static func parseAgyMCPListContainsGeminiWeb(_ stdout: String) -> Bool {
        for rawLine in stdout.split(whereSeparator: \.isNewline) {
            let trimmed = rawLine.trimmingCharacters(in: .whitespaces)
            guard !trimmed.isEmpty else { continue }
            let parts = trimmed.split(maxSplits: 3, omittingEmptySubsequences: true, whereSeparator: \.isWhitespace)
            guard let name = parts.first else { continue }
            let lowName = name.lowercased()
            if lowName == "name" { continue }
            if lowName == "gemini-web-mcp" || lowName == "gemini-web" {
                return true
            }
            if parts.count >= 4 && parts[3].lowercased().contains("gemini-web-mcp") {
                return true
            }
        }
        return false
    }

    func registerAgyCLIMCP(binPath: String) throws {
        guard let agyPath = resolvedAgyBinaryPath() else {
            throw ModuleManagerError.commandFailed("Antigravity CLI (agy) binary not found.")
        }
        let out = runAgyCLI(executable: agyPath, arguments: ["mcp", "add", "gemini-web-mcp", "--", binPath])
        guard out.exitCode == 0 else {
            let detail = (out.stderr.isEmpty ? out.stdout : out.stderr).trimmingCharacters(in: .whitespacesAndNewlines)
            throw ModuleManagerError.commandFailed(
                "Failed to register gemini-web-mcp with agy CLI: \(detail.isEmpty ? "exit \(out.exitCode)" : detail)"
            )
        }
    }

    func unregisterAgyCLIMCP() throws {
        if let agyPath = resolvedAgyBinaryPath() {
            let out = runAgyCLI(executable: agyPath, arguments: ["mcp", "remove", "gemini-web-mcp"])
            if out.exitCode != 0 {
                let detail = (out.stderr.isEmpty ? out.stdout : out.stderr).trimmingCharacters(in: .whitespacesAndNewlines)
                if !detail.lowercased().contains("not found") {
                    throw ModuleManagerError.commandFailed(
                        "Failed to unregister gemini-web-mcp from agy CLI: \(detail.isEmpty ? "exit \(out.exitCode)" : detail)"
                    )
                }
            }
        }
        removeAgyToolCacheSafely()
    }

    func removeAgyToolCacheSafely() {
        let components = [".gemini", "antigravity-cli", "mcp", "gemini-web-mcp"]
        var current = homeDirectory
        for component in components {
            current = current.appendingPathComponent(component, isDirectory: true)
            var st = stat()
            guard lstat(current.path, &st) == 0 else { return }
            let mode = st.st_mode & S_IFMT
            // Refuse to traverse or delete if any intermediate or leaf path is not a real directory.
            guard mode == S_IFDIR else { return }
        }
        try? FileManager.default.removeItem(at: current)
    }
}
