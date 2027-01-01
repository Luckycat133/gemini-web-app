import Foundation
import XCTest
@testable import GeminiWebCoreKit

private final class MockHandlerRegistry: @unchecked Sendable {
    private let lock = NSLock()
    private var handlers: [String: MockURLProtocol.Handler] = [:]

    func register(host: String, handler: @escaping MockURLProtocol.Handler) {
        lock.lock()
        handlers[host] = handler
        lock.unlock()
    }

    func unregister(host: String) {
        lock.lock()
        handlers.removeValue(forKey: host)
        lock.unlock()
    }

    func handler(for host: String) -> MockURLProtocol.Handler? {
        lock.lock()
        defer { lock.unlock() }
        return handlers[host]
    }
}

private final class MockURLProtocol: URLProtocol, @unchecked Sendable {
    typealias Handler = @Sendable (URLRequest) throws -> (HTTPURLResponse, Data)

    private static let registry = MockHandlerRegistry()

    static func register(host: String, handler: @escaping Handler) {
        registry.register(host: host, handler: handler)
    }

    static func unregister(host: String) {
        registry.unregister(host: host)
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        let host = request.url?.host ?? ""
        let handler = MockURLProtocol.registry.handler(for: host)

        guard let handler else {
            client?.urlProtocol(self, didFailWithError: URLError(.cannotFindHost))
            return
        }

        do {
            let (response, data) = try handler(request)
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        } catch {
            client?.urlProtocol(self, didFailWithError: error)
        }
    }

    override func stopLoading() {}
}

private func readRequestBody(_ request: URLRequest) -> Data? {
    if let body = request.httpBody {
        return body
    }
    guard let stream = request.httpBodyStream else { return nil }
    stream.open()
    defer { stream.close() }
    var data = Data()
    var buffer = [UInt8](repeating: 0, count: 4096)
    while stream.hasBytesAvailable {
        let count = stream.read(&buffer, maxLength: buffer.count)
        if count <= 0 { break }
        data.append(buffer, count: count)
    }
    return data
}

final class GatewayClientTests: XCTestCase {
    private func makeClient(host: String, apiKey: String? = nil) -> GatewayClient {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [MockURLProtocol.self]
        let session = URLSession(configuration: config)
        return GatewayClient(
            baseURL: URL(string: "http://\(host):18090")!,
            apiKey: apiKey,
            session: session
        )
    }

    func testConfigPatchJSONIncludesNullForUnboundedMaxQueue() {
        let patch = GatewayConfigPatch(
            maxConcurrency: 3,
            maxQueue: nil,
            updateMaxQueue: true,
            queueTimeoutSeconds: 45.0
        )
        let obj = patch.toJSONObject()
        XCTAssertEqual(obj["max_concurrency"] as? Int, 3)
        XCTAssertTrue(obj["max_queue"] is NSNull)
        XCTAssertEqual(obj["queue_timeout_seconds"] as? Double, 45.0)
    }

    func testConfigPatchJSONOmitsMaxQueueWhenFlagFalse() {
        let patch = GatewayConfigPatch(maxConcurrency: 2, maxQueue: 10, updateMaxQueue: false)
        let obj = patch.toJSONObject()
        XCTAssertEqual(obj["max_concurrency"] as? Int, 2)
        XCTAssertNil(obj["max_queue"])
    }

    func testFetchHealthDecodesAndSendsBearerToken() async throws {
        let host = "health-\(UUID().uuidString.lowercased()).localhost"
        defer { MockURLProtocol.unregister(host: host) }

        MockURLProtocol.register(host: host) { req in
            XCTAssertEqual(req.httpMethod, "GET")
            XCTAssertEqual(req.url?.path, "/health")
            XCTAssertEqual(req.value(forHTTPHeaderField: "Authorization"), "Bearer secret-key")

            let payload = """
            {
              "status": "ok",
              "service": "gemini-web-gateway",
              "version": "0.1.9",
              "client_initialized": true,
              "auth_status": "ok",
              "auth_reason": null,
              "web_task_approvals_enabled": true,
              "task_approval_watcher_running": false,
              "task_prefer_conversation_allow": true,
              "mac_app_approver_version": "0.1.3",
              "mac_app_approvals_enabled": false,
              "mac_app_ax_backend": "auto",
              "chat_only": false,
              "automatic_transport_fallback": false,
              "temporary_chat": false,
              "process_session_models": ["gemini-4-neon"],
              "process_session_max_prompt_bytes": 48000,
              "process_session_cooldowns": {},
              "auth_required": true,
              "prompt_cache_ttl_seconds": 3600,
              "sticky_sessions": 2,
              "sticky_chats": 3,
              "sticky_hits": 14,
              "sticky_misses": 2,
              "concurrency": {
                "max": 2,
                "active": 1,
                "queued": 0,
                "max_queue": null,
                "rejected": 0
              }
            }
            """
            let resp = HTTPURLResponse(url: req.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
            return (resp, Data(payload.utf8))
        }

        let client = makeClient(host: host, apiKey: "  secret-key  ")
        let health = try await client.fetchHealth()
        XCTAssertEqual(health.status, "ok")
        XCTAssertEqual(health.version, "0.1.9")
        XCTAssertEqual(health.stickyHits, 14)
        XCTAssertEqual(health.concurrency.max, 2)
        XCTAssertNil(health.concurrency.maxQueue)
    }

    func testFetchQueueAndPatchConfig() async throws {
        let host = "queue-\(UUID().uuidString.lowercased()).localhost"
        defer { MockURLProtocol.unregister(host: host) }

        MockURLProtocol.register(host: host) { req in
            switch (req.httpMethod, req.url?.path) {
            case ("GET", "/v1/gateway/queue"):
                let body = """
                {
                  "concurrency": {"max": 2, "active": 1, "queued": 1, "max_queue": 8, "rejected": 0},
                  "running": [{
                    "id": "slot-1", "endpoint": "/v1/messages", "model": "gemini-4-neon",
                    "thinking_level": "medium", "state": "running", "enqueued_at": 100.0,
                    "started_at": 100.2, "wait_ms": 200, "elapsed_ms": 1500
                  }],
                  "queued": [{
                    "id": "slot-2", "endpoint": "/v1/chat/completions", "model": "gemini-4-carbon",
                    "thinking_level": "high", "state": "queued", "enqueued_at": 101.0,
                    "started_at": null, "wait_ms": 700, "elapsed_ms": 700
                  }]
                }
                """
                let resp = HTTPURLResponse(url: req.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
                return (resp, Data(body.utf8))

            case ("PATCH", "/v1/gateway/config"):
                let bodyData = try XCTUnwrap(readRequestBody(req))
                let obj = try XCTUnwrap(JSONSerialization.jsonObject(with: bodyData) as? [String: Any])
                XCTAssertEqual(obj["max_concurrency"] as? Int, 4)
                XCTAssertTrue(obj["max_queue"] is NSNull)
                let reply = """
                {
                  "max_concurrency": 4,
                  "max_queue": null,
                  "queue_timeout_seconds": 120.0,
                  "temporary_chat": false,
                  "prompt_cache_ttl_seconds": 3600,
                  "process_session_models": ["gemini-4-neon"],
                  "process_session_max_prompt_bytes": 48000,
                  "chat_only": false,
                  "web_task_approvals_enabled": true,
                  "mac_app_approvals_enabled": false
                }
                """
                let resp = HTTPURLResponse(url: req.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
                return (resp, Data(reply.utf8))

            default:
                XCTFail("Unexpected request: \(req.httpMethod ?? "") \(req.url?.path ?? "")")
                let resp = HTTPURLResponse(url: req.url!, statusCode: 404, httpVersion: nil, headerFields: nil)!
                return (resp, Data())
            }
        }

        let client = makeClient(host: host)
        let queue = try await client.fetchQueue()
        XCTAssertEqual(queue.running.count, 1)
        XCTAssertEqual(queue.queued.count, 1)
        XCTAssertEqual(queue.queued[0].model, "gemini-4-carbon")

        let updated = try await client.patchConfig(
            GatewayConfigPatch(maxConcurrency: 4, maxQueue: nil, updateMaxQueue: true)
        )
        XCTAssertEqual(updated.maxConcurrency, 4)
        XCTAssertNil(updated.maxQueue)
    }

    func testFetchRequestsQueryParametersAndErrorHandling() async throws {
        let host = "reqs-\(UUID().uuidString.lowercased()).localhost"
        defer { MockURLProtocol.unregister(host: host) }

        MockURLProtocol.register(host: host) { req in
            if req.url?.path == "/v1/gateway/requests" {
                let items = URLComponents(url: req.url!, resolvingAgainstBaseURL: false)?.queryItems ?? []
                let map = Dictionary(uniqueKeysWithValues: items.map { ($0.name, $0.value ?? "") })
                XCTAssertEqual(map["limit"], "200")
                XCTAssertEqual(map["model"], "gemini-4-neon")
                XCTAssertEqual(map["status"], "error")
                let reply = """
                {
                  "count": 1,
                  "requests": [{
                    "id": "req-1", "timestamp": 1700000000.0, "endpoint": "/v1/messages",
                    "model": "gemini-4-neon", "thinking_level": "medium", "transport": "chat",
                    "temporary": false, "sticky_hit": true, "tools_count": 4, "tool_calls_count": 1,
                    "input_tokens_est": 500, "output_tokens_est": 120, "cached_tokens_est": 400,
                    "wait_ms": 10, "elapsed_ms": 2300, "status": "error",
                    "error_type": "upstream_error", "error_code": "502"
                  }]
                }
                """
                let resp = HTTPURLResponse(url: req.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
                return (resp, Data(reply.utf8))
            }

            let errBody = #"{"error":{"message":"max_concurrency must be between 1 and 16"}}"#
            let resp = HTTPURLResponse(url: req.url!, statusCode: 400, httpVersion: nil, headerFields: nil)!
            return (resp, Data(errBody.utf8))
        }

        let client = makeClient(host: host)
        let response = try await client.fetchRequests(limit: 999, model: "gemini-4-neon", status: "error")
        XCTAssertEqual(response.count, 1)
        XCTAssertEqual(response.requests.first?.errorCode, "502")

        do {
            _ = try await client.patchConfig(GatewayConfigPatch(maxConcurrency: 99))
            XCTFail("Expected HTTP 400 error")
        } catch let error as GatewayClientError {
            guard case .httpError(let statusCode, let message) = error else {
                XCTFail("Unexpected error variant: \(error)")
                return
            }
            XCTAssertEqual(statusCode, 400)
            XCTAssertEqual(message, "max_concurrency must be between 1 and 16")
        }
    }

    func testFetchQuotaParsesFlexibleSchema() async throws {
        let host = "quota-\(UUID().uuidString.lowercased()).localhost"
        defer { MockURLProtocol.unregister(host: host) }

        MockURLProtocol.register(host: host) { req in
            let payload = """
            {
              "ok": true,
              "data": {
                "account": {"tier": {"label": "Google AI Ultra"}},
                "abuse_status": "CLEAN",
                "quotas": [
                  {"label": "Pro Thinking", "remaining": 85, "limit": 100, "reset_at": "2026-12-16T08:00:00Z"}
                ]
              }
            }
            """
            let resp = HTTPURLResponse(url: req.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
            return (resp, Data(payload.utf8))
        }

        let client = makeClient(host: host)
        let quota = try await client.fetchQuota()
        XCTAssertTrue(quota.ok)
        XCTAssertEqual(quota.tier, "Google AI Ultra")
        XCTAssertEqual(quota.abuseStatus, "CLEAN")
        XCTAssertEqual(quota.buckets.count, 1)
        XCTAssertEqual(quota.buckets[0].remaining, 85)
        XCTAssertEqual(quota.buckets[0].limit, 100)
    }

    func testGatewayConfigPatchIncludesWebTaskApprovalFields() {
        let patch = GatewayConfigPatch(
            webTaskApprovalsEnabled: false,
            taskPreferConversationAllow: true
        )
        let json = patch.toJSONObject()
        XCTAssertEqual(json["web_task_approvals_enabled"] as? Bool, false)
        XCTAssertEqual(json["task_prefer_conversation_allow"] as? Bool, true)
        XCTAssertNil(json["max_concurrency"])
    }

    func testDecodeWebTaskApprovalsSnapshotInHealth() throws {
        let raw = """
        {
          "status": "ok",
          "service": "gemini-web-api",
          "version": "0.1.13",
          "client_initialized": true,
          "auth_status": "ready",
          "auth_reason": null,
          "web_task_approvals_enabled": true,
          "task_approval_watcher_running": true,
          "task_prefer_conversation_allow": true,
          "web_task_approvals": {
            "enabled": true,
            "watcher_running": true,
            "prefer_conversation_allow": true,
            "last_scan_at": 1797435000.5,
            "active_tasks": 2,
            "approved_total": 5,
            "recent_approvals": [{"chat_id": "c_abc123", "timestamp": 1797434990.0}],
            "last_error": null,
            "last_error_at": null
          },
          "mac_app_approver_version": "0.1.4",
          "mac_app_approvals_enabled": false,
          "mac_app_ax_backend": "cua-driver",
          "chat_only": true,
          "automatic_transport_fallback": false,
          "temporary_chat": true,
          "process_session_models": ["carbon", "helium", "neon"],
          "process_session_max_prompt_bytes": 700000,
          "process_session_cooldowns": {},
          "auth_required": false,
          "prompt_cache_ttl_seconds": 3600,
          "sticky_sessions": 0,
          "sticky_chats": 0,
          "sticky_hits": 0,
          "sticky_misses": 0,
          "concurrency": {"max": 2, "active": 0, "queued": 0, "max_queue": null, "rejected": 0}
        }
        """
        let health = try JSONDecoder().decode(GatewayHealth.self, from: Data(raw.utf8))
        XCTAssertEqual(health.webTaskApprovals?.activeTasks, 2)
        XCTAssertEqual(health.webTaskApprovals?.approvedTotal, 5)
        XCTAssertEqual(health.webTaskApprovals?.recentApprovals.first?.chatId, "c_abc123")
        XCTAssertFalse(health.isDegraded)
    }


    func testFetchModels() async throws {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [StubURLProtocol.self]
        let session = URLSession(configuration: config)

        StubURLProtocol.handler = { request in
            let url = try XCTUnwrap(request.url)
            XCTAssertEqual(url.path, "/v1/models")
            let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!
            let json = """
            {"data":[{"id":"gemini-4-neon","name":"Gemini 4 Neon","effort_levels":["low","medium","high"],"upstream_model_id":"797f3d0293f288ad"},{"id":"gemini-4-helium","name":"Gemini 4 Helium","effort_levels":["low","medium","high"],"upstream_model_id":"56fdd199312815e2"}]}
            """
            return (response, Data(json.utf8))
        }
        defer { StubURLProtocol.handler = nil }

        let client = GatewayClient(baseURL: URL(string: "http://127.0.0.1:18090")!, session: session)
        let models = try await client.fetchModels()
        XCTAssertEqual(models, ["gemini-4-neon", "gemini-4-helium"])
        let entries = try await client.fetchModelEntries()
        XCTAssertEqual(entries.first?.name, "Gemini 4 Neon")
        XCTAssertEqual(entries.last?.upstreamModelId, "56fdd199312815e2")
    }

    func testQuotaUses25SecondTimeoutAndStructuredErrorDetails() async throws {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [StubURLProtocol.self]
        let session = URLSession(configuration: config)

        StubURLProtocol.handler = { request in
            let url = try XCTUnwrap(request.url)
            if url.path == "/v1/quota" {
                XCTAssertGreaterThanOrEqual(request.timeoutInterval, 25)
                let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!
                return (response, Data(#"{"ok":true,"data":{"tier":"Ultra"}}"#.utf8))
            }
            let response = HTTPURLResponse(url: url, statusCode: 503, httpVersion: nil, headerFields: nil)!
            let body = #"{"error":{"message":"Chat retries paused","retry_cooldown_seconds":120,"hint":"Switch model or wait"}}"#.utf8
            return (response, Data(body))
        }
        defer { StubURLProtocol.handler = nil }

        let client = GatewayClient(baseURL: URL(string: "http://127.0.0.1:18090")!, session: session)
        let quota = try await client.fetchQuota()
        XCTAssertTrue(quota.ok)

        do {
            _ = try await client.fetchHealth()
            XCTFail("Expected 503 error")
        } catch let GatewayClientError.httpError(code, msg) {
            XCTAssertEqual(code, 503)
            XCTAssertTrue(msg.contains("cooldown 120s"))
            XCTAssertTrue(msg.contains("Switch model or wait"))
        }
    }

    func testURLValidationAndResponseCap() async throws {
        XCTAssertTrue(GatewayClient.isAllowedGatewayURL(URL(string: "http://127.0.0.1:18090")!))
        XCTAssertTrue(GatewayClient.isAllowedGatewayURL(URL(string: "https://example.com")!))
        XCTAssertTrue(GatewayClient.isAllowedGatewayURL(URL(string: "http://10.0.0.5:18090")!))
        XCTAssertTrue(GatewayClient.isAllowedGatewayURL(URL(string: "http://192.168.1.50:18090")!))
        XCTAssertTrue(GatewayClient.isAllowedGatewayURL(URL(string: "http://mac-studio.local:18090")!))
        XCTAssertFalse(GatewayClient.isAllowedGatewayURL(URL(string: "http://example.com:18090")!))
        XCTAssertFalse(GatewayClient.isAllowedGatewayURL(URL(string: "file:///etc/passwd")!))

        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [StubURLProtocol.self]
        StubURLProtocol.handler = { request in
            let resp = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
            return (resp, Data(repeating: 0x41, count: 2048))
        }
        let session = URLSession(configuration: config)
        let client = GatewayClient(
            baseURL: URL(string: "http://127.0.0.1:18090")!,
            session: session,
            maxResponseBytes: 1024
        )

        do {
            _ = try await client.fetchHealth()
            XCTFail("Expected responseTooLarge error")
        } catch let error as GatewayClientError {
            guard case .responseTooLarge(1024) = error else {
                XCTFail("Unexpected error: \(error)")
                return
            }
        }
    }

    func testDecodeHealthQuotaReserveAndAccountAbuseGuard() throws {
        let json = """
        {
          "status": "ok",
          "service": "gemini-web-api",
          "version": "0.1.43",
          "client_initialized": true,
          "auth_status": "ok",
          "auth_reason": null,
          "quota_reserve": {
            "enabled": true,
            "reserve_percent": 10.0,
            "protected": true,
            "remaining_percent": 8.5,
            "reset_at": "2027-01-02T05:00:00Z"
          },
          "account_abuse_guard": {
            "checked": true,
            "is_clean": false,
            "status_code": 429,
            "signal": "rate_limit_burst",
            "paused": true,
            "pause_reason": "upstream_429",
            "pause_remaining_seconds": 45,
            "upstream_block_streak": 2
          },
          "web_task_approvals_enabled": true,
          "task_approval_watcher_running": true,
          "task_prefer_conversation_allow": true,
          "mac_app_approver_version": "0.1.17",
          "mac_app_approvals_enabled": true,
          "mac_app_ax_backend": "native",
          "chat_only": false,
          "automatic_transport_fallback": true,
          "temporary_chat": true,
          "process_session_models": ["neon"],
          "process_session_max_prompt_bytes": 48000,
          "process_session_cooldowns": {},
          "auth_required": false,
          "prompt_cache_ttl_seconds": 3600,
          "sticky_sessions": 2,
          "sticky_chats": 2,
          "sticky_hits": 8,
          "sticky_misses": 2,
          "concurrency": {"max": 3, "active": 1, "queued": 0, "max_queue": 16, "rejected": 0}
        }
        """
        let decoded = try JSONDecoder().decode(GatewayHealth.self, from: Data(json.utf8))
        XCTAssertEqual(decoded.quotaReserve?.enabled, true)
        XCTAssertEqual(decoded.quotaReserve?.reservePercent, 10.0)
        XCTAssertEqual(decoded.quotaReserve?.protected, true)
        XCTAssertEqual(decoded.quotaReserve?.remainingPercent, 8.5)
        XCTAssertEqual(decoded.quotaReserve?.resetAt, "2027-01-02T05:00:00Z")

        XCTAssertEqual(decoded.accountAbuseGuard?.checked, true)
        XCTAssertEqual(decoded.accountAbuseGuard?.isClean, false)
        XCTAssertEqual(decoded.accountAbuseGuard?.statusCode, 429)
        XCTAssertEqual(decoded.accountAbuseGuard?.signal, "rate_limit_burst")
        XCTAssertEqual(decoded.accountAbuseGuard?.paused, true)
        XCTAssertEqual(decoded.accountAbuseGuard?.pauseReason, "upstream_429")
        XCTAssertEqual(decoded.accountAbuseGuard?.pauseRemainingSeconds, 45)
        XCTAssertEqual(decoded.accountAbuseGuard?.upstreamBlockStreak, 2)
        XCTAssertEqual(decoded.accountAbuseGuard?.needsAttention, true)

        let cleanGuard = AccountAbuseGuardSnapshot(checked: true, isClean: true, paused: false, upstreamBlockStreak: 0)
        XCTAssertFalse(cleanGuard.needsAttention)
    }
}
