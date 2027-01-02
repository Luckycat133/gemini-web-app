import Foundation
import Testing
@testable import GeminiWebCoreKit

struct Wave4IntegrationTests {
    private func makeTempDir() throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("gemini-studio-wave4-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private func makeExecutable(at url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try "#!/bin/sh\nexit 0\n".write(to: url, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
    }

    @Test
    func codexMCPUsesCodexHomeAndStartupTimeout60AndCopilotUsesLocalSchema() throws {
        let temp = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: temp) }

        let binDir = temp.appendingPathComponent("bin", isDirectory: true)
        try makeExecutable(at: binDir.appendingPathComponent("gemini-web-mcp"))

        let customCodexHome = temp.appendingPathComponent("alt-codex", isDirectory: true)
        try FileManager.default.createDirectory(at: customCodexHome, withIntermediateDirectories: true)
        let codexConfig = customCodexHome.appendingPathComponent("config.toml")
        try "model = \"gpt-5\"\n".write(to: codexConfig, atomically: true, encoding: .utf8)

        let copilotConfig = temp.appendingPathComponent(".copilot/mcp-config.json")
        try FileManager.default.createDirectory(at: copilotConfig.deletingLastPathComponent(), withIntermediateDirectories: true)
        try "{}".write(to: copilotConfig, atomically: true, encoding: .utf8)

        let mgr = ModuleManager(
            homeDirectory: temp,
            launchAgentsDirectory: temp.appendingPathComponent("LaunchAgents"),
            binDirectory: binDir,
            environment: ["CODEX_HOME": customCodexHome.path]
        )

        _ = try mgr.registerMCPClient(id: "codex")
        let codexText = try String(contentsOf: codexConfig, encoding: .utf8)
        #expect(codexText.contains("[mcp_servers.gemini-web-mcp]"))
        #expect(codexText.contains("startup_timeout_sec = 60"))
        #expect(!FileManager.default.fileExists(atPath: temp.appendingPathComponent(".codex/config.toml").path))

        _ = try mgr.registerMCPClient(id: "copilot")
        let copilotObj = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: copilotConfig)) as? [String: Any])
        let servers = try #require(copilotObj["mcpServers"] as? [String: Any])
        let entry = try #require(servers["gemini-web-mcp"] as? [String: Any])
        #expect(entry["type"] as? String == "local")
        #expect(entry["tools"] as? [String] == ["*"])
        #expect(entry["timeout"] as? Int == 30000)

        let detected = mgr.detectMCPClients()
        #expect(detected.first(where: { $0.id == "codex" })?.registered == true)
        #expect(detected.first(where: { $0.id == "copilot" })?.registered == true)

        _ = try mgr.unregisterMCPClient(id: "copilot")
        let afterCopilot = mgr.detectMCPClients()
        #expect(afterCopilot.first(where: { $0.id == "copilot" })?.registered == false)
    }

    @Test
    func agyCLIMCPDetectionRegistrationAndCacheCleanup() throws {
        let temp = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: temp) }

        let binDir = temp.appendingPathComponent("bin", isDirectory: true)
        let mcpBin = binDir.appendingPathComponent("gemini-web-mcp")
        let agyBin = binDir.appendingPathComponent("agy")
        try makeExecutable(at: mcpBin)
        try makeExecutable(at: agyBin)

        final class AgyState: @unchecked Sendable {
            private let lock = NSLock()
            var registered = false
            var calls: [[String]] = []
            func run(_ args: [String]) -> CommandOutput {
                lock.lock(); defer { lock.unlock() }
                calls.append(args)
                if args == ["mcp", "list"] {
                    let out = registered
                        ? "NAME TYPE STATUS COMMAND/URL\ngemini-web-mcp stdio ready \(args.joined())\n"
                        : "NAME TYPE STATUS COMMAND/URL\n"
                    return CommandOutput(exitCode: 0, stdout: out, stderr: "")
                }
                if args.prefix(3) == ["mcp", "add", "gemini-web-mcp"] {
                    registered = true
                    return CommandOutput(exitCode: 0, stdout: "added\n", stderr: "")
                }
                if args == ["mcp", "remove", "gemini-web-mcp"] {
                    registered = false
                    return CommandOutput(exitCode: 0, stdout: "removed\n", stderr: "")
                }
                return CommandOutput(exitCode: 1, stdout: "", stderr: "unexpected")
            }
        }

        let state = AgyState()
        let mgr = ModuleManager(
            homeDirectory: temp,
            launchAgentsDirectory: temp.appendingPathComponent("LaunchAgents"),
            binDirectory: binDir,
            environment: ["RAE_AGY_BIN": agyBin.path],
            syncCommandRunner: { _, args in state.run(args) }
        )

        let before = try #require(mgr.detectMCPClients().first(where: { $0.id == "agy-cli" }))
        #expect(before.detected == true)
        #expect(before.registered == false)

        _ = try mgr.registerMCPClient(id: "agy-cli")
        let afterAdd = try #require(mgr.detectMCPClients().first(where: { $0.id == "agy-cli" }))
        #expect(afterAdd.registered == true)

        // Create stale tool-schema cache directory and verify unregister deletes it safely.
        let cacheDir = mgr.agyToolCacheDirectory()
        try FileManager.default.createDirectory(at: cacheDir, withIntermediateDirectories: true)
        try "{}".write(to: cacheDir.appendingPathComponent("tools.json"), atomically: true, encoding: .utf8)
        #expect(FileManager.default.fileExists(atPath: cacheDir.path))

        _ = try mgr.unregisterMCPClient(id: "agy-cli")
        #expect(!FileManager.default.fileExists(atPath: cacheDir.path))

        // Verify symlinked leaf directory is never followed/removed.
        let outsideTarget = temp.appendingPathComponent("outside-keep", isDirectory: true)
        try FileManager.default.createDirectory(at: outsideTarget, withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(at: cacheDir, withDestinationURL: outsideTarget)
        mgr.removeAgyToolCacheSafely()
        #expect(FileManager.default.fileExists(atPath: outsideTarget.path))

        // Verify symlinked intermediate `mcp` directory is also never traversed/removed.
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
    func endpointPreflightClassifiesStatusesAndRedactsSecrets() async throws {
        final class PreflightProtocol: URLProtocol, @unchecked Sendable {
            override class func canInit(with request: URLRequest) -> Bool { true }
            override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
            override func startLoading() {
                let path = request.url?.path ?? ""
                let (code, body): (Int, String)
                switch path {
                case "/health":
                    code = 200
                    body = #"{"status":"ok","service":"gemini-web-api","version":"0.1.43","client_initialized":true,"auth_status":"ok","auth_reason":null,"web_task_approvals_enabled":true,"task_approval_watcher_running":true,"task_prefer_conversation_allow":true,"mac_app_approver_version":"0.1.17","mac_app_approvals_enabled":true,"mac_app_ax_backend":"native","chat_only":false,"automatic_transport_fallback":true,"temporary_chat":true,"process_session_models":[],"process_session_max_prompt_bytes":48000,"process_session_cooldowns":{},"auth_required":false,"prompt_cache_ttl_seconds":3600,"sticky_sessions":0,"sticky_chats":0,"sticky_hits":0,"sticky_misses":0,"concurrency":{"max":3,"active":0,"queued":0,"max_queue":16,"rejected":0}}"#
                case "/v1/models":
                    code = 401
                    body = #"{"error":{"message":"Unauthorized"}}"#
                case "/v1/quota":
                    code = 503
                    body = #"{"ok":false,"error":"Upstream rejected Bearer super-secret-key-999 and __Secure-1PSID=rawcookie123"}"#
                default:
                    code = 404
                    body = "{}"
                }
                let resp = HTTPURLResponse(url: request.url!, statusCode: code, httpVersion: nil, headerFields: nil)!
                client?.urlProtocol(self, didReceive: resp, cacheStoragePolicy: .notAllowed)
                client?.urlProtocol(self, didLoad: Data(body.utf8))
                client?.urlProtocolDidFinishLoading(self)
            }
            override func stopLoading() {}
        }

        let cfg = URLSessionConfiguration.ephemeral
        cfg.protocolClasses = [PreflightProtocol.self]
        let svc = EndpointPreflightService(urlSession: URLSession(configuration: cfg))
        let report = await svc.run(baseURL: URL(string: "http://127.0.0.1:18090")!, apiKey: "super-secret-key-999")

        #expect(report.items.count == 3)
        #expect(report.items.first(where: { $0.path == "/health" })?.status == .ok)
        #expect(report.items.first(where: { $0.path == "/v1/models" })?.status == .authError)
        let quotaItem = try #require(report.items.first(where: { $0.path == "/v1/quota" }))
        #expect(quotaItem.status == .degraded)
        #expect(!quotaItem.detail.contains("super-secret-key-999"))
        #expect(!quotaItem.detail.contains("rawcookie123"))
        #expect(quotaItem.detail.contains("[REDACTED]"))
        #expect(report.overallStatus == .authError)
    }

    @Test
    func endpointPreflightPreservesReverseProxyPathAndRedactsBasicJSONAndMultiCookie() async throws {
        final class PrefixedProxyProtocol: URLProtocol, @unchecked Sendable {
            private static let lock = NSLock()
            nonisolated(unsafe) static var seenPaths: [String] = []

            static func reset() {
                lock.lock(); defer { lock.unlock() }
                seenPaths = []
            }

            static func snapshot() -> [String] {
                lock.lock(); defer { lock.unlock() }
                return seenPaths
            }

            override class func canInit(with request: URLRequest) -> Bool { true }
            override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
            override func startLoading() {
                let path = request.url?.path ?? ""
                Self.lock.lock()
                Self.seenPaths.append(path)
                Self.lock.unlock()
                let resp = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
                let body: String
                if path == "/gemini/v1/models" {
                    body = #"{"data":[{"id":"gemini-4-neon"}]}"#
                } else if path == "/gemini/v1/quota" {
                    body = #"{"ok":true}"#
                } else if path == "/gemini/health" {
                    body = #"{"status":"ok","service":"gemini-web-api","version":"0.1.43","client_initialized":true,"auth_status":"ok","auth_reason":null,"web_task_approvals_enabled":true,"task_approval_watcher_running":true,"task_prefer_conversation_allow":true,"mac_app_approver_version":"0.1.17","mac_app_approvals_enabled":true,"mac_app_ax_backend":"native","chat_only":false,"automatic_transport_fallback":true,"temporary_chat":true,"process_session_models":[],"process_session_max_prompt_bytes":48000,"process_session_cooldowns":{},"auth_required":false,"prompt_cache_ttl_seconds":3600,"sticky_sessions":0,"sticky_chats":0,"sticky_hits":0,"sticky_misses":0,"concurrency":{"max":3,"active":0,"queued":0,"max_queue":16,"rejected":0}}"#
                } else {
                    body = "{}"
                }
                client?.urlProtocol(self, didReceive: resp, cacheStoragePolicy: .notAllowed)
                client?.urlProtocol(self, didLoad: Data(body.utf8))
                client?.urlProtocolDidFinishLoading(self)
            }
            override func stopLoading() {}
        }

        // Verify redaction for Basic auth, JSON-quoted secret fields, and multi-pair Cookie headers.
        let basicRedacted = EndpointPreflightService.redact("Authorization: Basic dXNlcjpzZWNyZXRwYXNz")
        #expect(!basicRedacted.contains("dXNlcjpzZWNyZXRwYXNz"))
        #expect(basicRedacted.contains("Basic [REDACTED]"))

        let jsonRedacted = EndpointPreflightService.redact(#"{"x-api-key": "my-secret-123", "api_key": "other-secret-456"}"#)
        #expect(!jsonRedacted.contains("my-secret-123"))
        #expect(!jsonRedacted.contains("other-secret-456"))

        let cookieRedacted = EndpointPreflightService.redact("Cookie: a=1; b=secret2; __Secure-1PSID=rawcookie999")
        #expect(!cookieRedacted.contains("secret2"))
        #expect(!cookieRedacted.contains("rawcookie999"))
        #expect(cookieRedacted.contains("a=[REDACTED]"))
        #expect(cookieRedacted.contains("b=[REDACTED]"))

        // Verify path prefix is preserved on reverse-proxied base URLs.
        PrefixedProxyProtocol.reset()
        let cfg = URLSessionConfiguration.ephemeral
        cfg.protocolClasses = [PrefixedProxyProtocol.self]
        let svc = EndpointPreflightService(urlSession: URLSession(configuration: cfg))
        let report = await svc.run(baseURL: URL(string: "http://127.0.0.1:18090/gemini/")!, apiKey: nil)
        #expect(report.overallStatus == .ok)
        let seen = Set(PrefixedProxyProtocol.snapshot())
        #expect(seen == Set(["/gemini/health", "/gemini/v1/models", "/gemini/v1/quota"]))

        // Verify disallowed plaintext remote HTTP URL is rejected cleanly.
        let blockedReport = await svc.run(baseURL: URL(string: "http://example.com:18090")!, apiKey: nil)
        #expect(blockedReport.overallStatus == .unreachable)
        #expect(blockedReport.items.allSatisfy { $0.status == .unreachable })
    }
}
