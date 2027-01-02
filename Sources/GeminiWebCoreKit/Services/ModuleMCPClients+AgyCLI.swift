import Darwin
import Foundation

extension ModuleManager {
    static let agyCLIClientID = "agy-cli"

    public func agyToolCacheDirectory() -> URL {
        homeDirectory.appendingPathComponent(".gemini/antigravity-cli/mcp/gemini-web-mcp", isDirectory: true)
    }

    public func resolvedAgyBinaryPath() -> String? {
        let fm = FileManager.default
        if let override = environment["RAE_AGY_BIN"]?.trimmingCharacters(in: .whitespacesAndNewlines), !override.isEmpty {
            return override.contains("/") ? (fm.isExecutableFile(atPath: override) ? override : nil) : findExecutableInPath(override)
        }
        let candidates = [binDirectory.appendingPathComponent("agy").path]
            + (findExecutableInPath("agy").map { [$0] } ?? [])
            + ["/opt/homebrew/bin/agy", "/usr/local/bin/agy", homeDirectory.appendingPathComponent(".local/bin/agy").path]
        return candidates.first { fm.isExecutableFile(atPath: $0) }
    }

    private func findExecutableInPath(_ name: String) -> String? {
        (environment["PATH"] ?? "").split(separator: ":")
            .map { URL(fileURLWithPath: String($0), isDirectory: true).appendingPathComponent(name).path }
            .first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    private func runAgyCLI(executable: String, arguments: [String]) -> CommandOutput {
        if let custom = syncCommandRunner { return custom(executable, arguments) }
        let res = BoundedProcessRunner.runSync(executable: executable, arguments: arguments, environment: environment, timeoutSeconds: 8)
        return CommandOutput(exitCode: res.exitCode, stdout: res.stdout, stderr: res.stderr)
    }

    func detectAgyCLIMCPClient() -> MCPClientRegistration {
        guard let agyPath = resolvedAgyBinaryPath() else {
            return MCPClientRegistration(id: Self.agyCLIClientID, name: "Antigravity CLI (agy)", configPath: agyToolCacheDirectory().deletingLastPathComponent().path, detected: false, registered: false, format: "cli")
        }
        let out = runAgyCLI(executable: agyPath, arguments: ["mcp", "list"])
        return MCPClientRegistration(
            id: Self.agyCLIClientID, name: "Antigravity CLI (agy)", configPath: agyPath,
            detected: true, registered: out.exitCode == 0 && Self.parseAgyMCPListContainsGeminiWeb(out.stdout), format: "cli"
        )
    }

    static func parseAgyMCPListContainsGeminiWeb(_ stdout: String) -> Bool {
        for rawLine in stdout.split(whereSeparator: \.isNewline) {
            let parts = rawLine.trimmingCharacters(in: .whitespaces).split(maxSplits: 3, omittingEmptySubsequences: true, whereSeparator: \.isWhitespace)
            guard let name = parts.first?.lowercased(), name != "name" else { continue }
            if name == "gemini-web-mcp" || name == "gemini-web" || (parts.count >= 4 && parts[3].lowercased().contains("gemini-web-mcp")) { return true }
        }
        return false
    }

    func registerAgyCLIMCP(binPath: String) throws {
        guard let agyPath = resolvedAgyBinaryPath() else { throw ModuleManagerError.commandFailed("Antigravity CLI (agy) binary not found.") }
        let out = runAgyCLI(executable: agyPath, arguments: ["mcp", "add", "gemini-web-mcp", "--", binPath])
        guard out.exitCode == 0 else {
            let detail = (out.stderr.isEmpty ? out.stdout : out.stderr).trimmingCharacters(in: .whitespacesAndNewlines)
            throw ModuleManagerError.commandFailed("Failed to register gemini-web-mcp with agy CLI: \(detail.isEmpty ? "exit \(out.exitCode)" : detail)")
        }
    }

    func unregisterAgyCLIMCP() throws {
        if let agyPath = resolvedAgyBinaryPath() {
            let out = runAgyCLI(executable: agyPath, arguments: ["mcp", "remove", "gemini-web-mcp"])
            if out.exitCode != 0 {
                let detail = (out.stderr.isEmpty ? out.stdout : out.stderr).trimmingCharacters(in: .whitespacesAndNewlines)
                if !detail.lowercased().contains("not found") {
                    throw ModuleManagerError.commandFailed("Failed to unregister gemini-web-mcp from agy CLI: \(detail.isEmpty ? "exit \(out.exitCode)" : detail)")
                }
            }
        }
        removeAgyToolCacheSafely()
    }

    func removeAgyToolCacheSafely() {
        var current = homeDirectory
        for component in [".gemini", "antigravity-cli", "mcp", "gemini-web-mcp"] {
            current = current.appendingPathComponent(component, isDirectory: true)
            var st = stat()
            guard lstat(current.path, &st) == 0, (st.st_mode & S_IFMT) == S_IFDIR else { return }
        }
        try? FileManager.default.removeItem(at: current)
    }
}
