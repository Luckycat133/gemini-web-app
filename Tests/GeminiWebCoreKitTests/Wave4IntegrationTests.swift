import Foundation
import Testing
@testable import GeminiWebCoreKit

struct Wave4IntegrationTests {
    @Test
    func codexCopilotAndAgyCLIMCPRegistrationAndSymlinkSafeCacheCleanup() throws {
        let temp = try TestHelpers.makeTempDir("wave4-mcp")
        defer { try? FileManager.default.removeItem(at: temp) }
        let binDir = temp.appendingPathComponent("bin", isDirectory: true)
        try TestHelpers.makeExecutable(at: binDir.appendingPathComponent("gemini-web-mcp"))
        let agyBin = try TestHelpers.makeExecutable(at: binDir.appendingPathComponent("agy"))

        let customCodex = temp.appendingPathComponent("alt-codex", isDirectory: true)
        try FileManager.default.createDirectory(at: customCodex, withIntermediateDirectories: true)
        let codexCfg = customCodex.appendingPathComponent("config.toml")
        try "model = \"gpt-5\"\n".write(to: codexCfg, atomically: true, encoding: .utf8)
        let copilotCfg = temp.appendingPathComponent(".copilot/mcp-config.json")
        try FileManager.default.createDirectory(at: copilotCfg.deletingLastPathComponent(), withIntermediateDirectories: true)
        try "{}".write(to: copilotCfg, atomically: true, encoding: .utf8)

        let agyReg = LockedBox(false)
        let mgr = ModuleManager(
            homeDirectory: temp, launchAgentsDirectory: temp.appendingPathComponent("LaunchAgents"),
            binDirectory: binDir, environment: ["CODEX_HOME": customCodex.path, "RAE_AGY_BIN": agyBin.path],
            syncCommandRunner: { _, args in
                if args == ["mcp", "list"] {
                    return CommandOutput(exitCode: 0, stdout: agyReg.current ? "NAME TYPE STATUS COMMAND\ngemini-web-mcp stdio ready bin\n" : "NAME TYPE STATUS COMMAND\n", stderr: "")
                }
                if args.prefix(3) == ["mcp", "add", "gemini-web-mcp"] { agyReg.withLock { $0 = true }; return CommandOutput(exitCode: 0, stdout: "added\n", stderr: "") }
                if args == ["mcp", "remove", "gemini-web-mcp"] { agyReg.withLock { $0 = false }; return CommandOutput(exitCode: 0, stdout: "removed\n", stderr: "") }
                return CommandOutput(exitCode: 1, stdout: "", stderr: "unexpected")
            }
        )

        _ = try mgr.registerMCPClient(id: "codex")
        let codexText = try String(contentsOf: codexCfg, encoding: .utf8)
        #expect(codexText.contains("[mcp_servers.gemini-web-mcp]") && codexText.contains("startup_timeout_sec = 60"))
        #expect(!FileManager.default.fileExists(atPath: temp.appendingPathComponent(".codex/config.toml").path))

        _ = try mgr.registerMCPClient(id: "copilot")
        let cpEntry = try #require(((JSONSerialization.jsonObject(with: Data(contentsOf: copilotCfg)) as? [String: Any])?["mcpServers"] as? [String: Any])?["gemini-web-mcp"] as? [String: Any])
        #expect(cpEntry["type"] as? String == "local" && cpEntry["tools"] as? [String] == ["*"] && cpEntry["timeout"] as? Int == 30000)
        _ = try mgr.unregisterMCPClient(id: "copilot")
        #expect(mgr.detectMCPClients().first(where: { $0.id == "copilot" })?.registered == false)

        // agy CLI register/unregister + symlink-safe cache cleanup
        #expect(mgr.detectMCPClients().first(where: { $0.id == "agy-cli" })?.registered == false)
        _ = try mgr.registerMCPClient(id: "agy-cli")
        #expect(mgr.detectMCPClients().first(where: { $0.id == "agy-cli" })?.registered == true)
        let cacheDir = mgr.agyToolCacheDirectory()
        try FileManager.default.createDirectory(at: cacheDir, withIntermediateDirectories: true)
        try "{}".write(to: cacheDir.appendingPathComponent("tools.json"), atomically: true, encoding: .utf8)
        _ = try mgr.unregisterMCPClient(id: "agy-cli")
        #expect(!FileManager.default.fileExists(atPath: cacheDir.path))

        let outside = temp.appendingPathComponent("outside-keep", isDirectory: true)
        try FileManager.default.createDirectory(at: outside, withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(at: cacheDir, withDestinationURL: outside)
        mgr.removeAgyToolCacheSafely()
        #expect(FileManager.default.fileExists(atPath: outside.path))

        let mcpParent = cacheDir.deletingLastPathComponent()
        try FileManager.default.removeItem(at: mcpParent)
        let outsideMCP = temp.appendingPathComponent("outside-mcp", isDirectory: true)
        let outsideLeaf = outsideMCP.appendingPathComponent("gemini-web-mcp", isDirectory: true)
        try FileManager.default.createDirectory(at: outsideLeaf, withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(at: mcpParent, withDestinationURL: outsideMCP)
        mgr.removeAgyToolCacheSafely()
        #expect(FileManager.default.fileExists(atPath: outsideLeaf.path))
    }

    @Test
    func endpointPreflightStatusesProxyPrefixAndRedaction() async throws {
        // Redaction unit checks
        let basic = EndpointPreflightService.redact("Authorization: Basic dXNlcjpzZWNyZXRwYXNz")
        #expect(!basic.contains("dXNlcjpzZWNyZXRwYXNz") && basic.contains("Basic [REDACTED]"))
        let json = EndpointPreflightService.redact(#"{"x-api-key": "my-secret-123", "api_key": "other-secret-456"}"#)
        #expect(!json.contains("my-secret-123") && !json.contains("other-secret-456"))
        let cookie = EndpointPreflightService.redact("Cookie: a=1; b=secret2; __Secure-1PSID=rawcookie999")
        #expect(!cookie.contains("secret2") && !cookie.contains("rawcookie999") && cookie.contains("a=[REDACTED]") && cookie.contains("b=[REDACTED]"))

        // Mixed status classification + redaction
        let h1 = "pf1-\(UUID().uuidString.lowercased()).localhost"
        defer { TestHTTPProtocol.unregister(host: h1) }
        let svc1 = EndpointPreflightService(urlSession: TestHTTPProtocol.makeSession(host: h1) { req in
            switch req.url?.path {
            case "/health": TestHelpers.httpResponse(req, body: TestHelpers.healthJSON())
            case "/v1/models": TestHelpers.httpResponse(req, code: 401, body: #"{"error":{"message":"Unauthorized"}}"#)
            case "/v1/quota": TestHelpers.httpResponse(req, code: 503, body: #"{"ok":false,"error":"Upstream rejected Bearer super-secret-key-999 and __Secure-1PSID=rawcookie123"}"#)
            default: TestHelpers.httpResponse(req, code: 404, body: "{}")
            }
        })
        let r1 = await svc1.run(baseURL: URL(string: "http://\(h1):18090")!, apiKey: "super-secret-key-999")
        #expect(r1.overallStatus == .authError && r1.items.first(where: { $0.path == "/health" })?.status == .ok)
        let qItem = try #require(r1.items.first(where: { $0.path == "/v1/quota" }))
        #expect(qItem.status == .degraded && !qItem.detail.contains("super-secret-key-999") && !qItem.detail.contains("rawcookie123") && qItem.detail.contains("[REDACTED]"))

        // Reverse proxy path prefix preserved + plaintext public HTTP rejected
        let h2 = "pf2-\(UUID().uuidString.lowercased()).localhost"
        defer { TestHTTPProtocol.unregister(host: h2) }
        let seen = LockedBox<[String]>([])
        let svc2 = EndpointPreflightService(urlSession: TestHTTPProtocol.makeSession(host: h2) { req in
            let p = req.url?.path ?? ""
            seen.withLock { $0.append(p) }
            if p == "/gemini/health" { return TestHelpers.httpResponse(req, body: TestHelpers.healthJSON()) }
            if p == "/gemini/v1/models" { return TestHelpers.httpResponse(req, body: #"{"data":[{"id":"gemini-4-neon"}]}"#) }
            return TestHelpers.httpResponse(req, body: #"{"ok":true}"#)
        })
        let r2 = await svc2.run(baseURL: URL(string: "http://\(h2):18090/gemini/")!, apiKey: nil)
        #expect(r2.overallStatus == .ok && Set(seen.current) == Set(["/gemini/health", "/gemini/v1/models", "/gemini/v1/quota"]))
        let blocked = await svc2.run(baseURL: URL(string: "http://example.com:18090")!, apiKey: nil)
        #expect(blocked.overallStatus == .unreachable && blocked.items.allSatisfy { $0.status == .unreachable })
    }
}
