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

    func testFetchQuotaParsesLiveCore0111Schema() async throws {
        let host = "quota-live-\(UUID().uuidString.lowercased()).localhost"
        defer { MockURLProtocol.unregister(host: host) }

        MockURLProtocol.register(host: host) { req in
            let payload = """
            {
              "ok": true,
              "data": {
                "tier": {"id": "ultra", "label": "Google AI Ultra"},
                "ai_credits_remaining": 12500,
                "current_5h": {
                  "remaining_credits": 420,
                  "total_credits": 500,
                  "usage_percentage": 16.0,
                  "reset_at": "2026-12-17T10:00:00Z"
                },
                "weekly": {
                  "remaining_credits": 3200,
                  "total_credits": 4000,
                  "usage_percentage": 20.0,
                  "reset_at": "2026-12-22T00:00:00Z"
                }
              },
              "error": null
            }
            """
            let resp = HTTPURLResponse(url: req.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
            return (resp, Data(payload.utf8))
        }

        let client = makeClient(host: host)
        let quota = try await client.fetchQuota()
        XCTAssertTrue(quota.ok)
        XCTAssertEqual(quota.tier, "Google AI Ultra")
        XCTAssertEqual(quota.aiCreditsRemaining, 12500)
        XCTAssertNil(quota.error)
        XCTAssertEqual(quota.buckets.count, 3)

        XCTAssertEqual(quota.buckets[0].id, "current_5h")
        XCTAssertEqual(quota.buckets[0].remaining, 420)
        XCTAssertEqual(quota.buckets[0].limit, 500)
        XCTAssertEqual(quota.buckets[0].usagePercentage, 16.0)
        XCTAssertEqual(quota.buckets[0].resetAt, "2026-12-17T10:00:00Z")

        XCTAssertEqual(quota.buckets[1].id, "weekly")
        XCTAssertEqual(quota.buckets[1].remaining, 3200)
        XCTAssertEqual(quota.buckets[1].limit, 4000)
        XCTAssertEqual(quota.buckets[1].usagePercentage, 20.0)

        XCTAssertEqual(quota.buckets[2].id, "ai_credits")
        XCTAssertEqual(quota.buckets[2].remaining, 12500)
    }

    func testFetchQuotaDecodesHTTP503JSONErrorBody() async throws {
        let host = "quota-503-\(UUID().uuidString.lowercased()).localhost"
        defer { MockURLProtocol.unregister(host: host) }

        MockURLProtocol.register(host: host) { req in
            let payload = #"{"ok": false, "data": null, "error": "Gemini session cookies expired"}"#
            let resp = HTTPURLResponse(url: req.url!, statusCode: 503, httpVersion: nil, headerFields: nil)!
            return (resp, Data(payload.utf8))
        }

        let client = makeClient(host: host)
        let quota = try await client.fetchQuota()
        XCTAssertFalse(quota.ok)
        XCTAssertTrue(quota.buckets.isEmpty)
        XCTAssertEqual(quota.error, "Gemini session cookies expired")
    }

    func testFetchQuotaForcesNotOKOnHTTP503EvenIfJSONClaimsOKTrue() async throws {
        let host = "quota-503-ok-\(UUID().uuidString.lowercased()).localhost"
        defer { MockURLProtocol.unregister(host: host) }

        MockURLProtocol.register(host: host) { req in
            let payload = #"{"ok": true, "data": {"ai_credits_remaining": 500}, "error": null}"#
            let resp = HTTPURLResponse(url: req.url!, statusCode: 503, httpVersion: nil, headerFields: nil)!
            return (resp, Data(payload.utf8))
        }

        let client = makeClient(host: host)
        let quota = try await client.fetchQuota()
        XCTAssertFalse(quota.ok)
        XCTAssertEqual(quota.error, "Gateway HTTP 503")
        XCTAssertEqual(quota.aiCreditsRemaining, 500)
    }

    func testFetchQuotaThrowsHTTPErrorOnNonJSONHTML503() async throws {
        let host = "quota-503-html-\(UUID().uuidString.lowercased()).localhost"
        defer { MockURLProtocol.unregister(host: host) }

        MockURLProtocol.register(host: host) { req in
            let payload = "<html><body><h1>503 Service Unavailable</h1></body></html>"
            let resp = HTTPURLResponse(url: req.url!, statusCode: 503, httpVersion: nil, headerFields: nil)!
            return (resp, Data(payload.utf8))
        }

        let client = makeClient(host: host)
        do {
            _ = try await client.fetchQuota()
            XCTFail("Expected GatewayClientError.httpError(503)")
        } catch let error as GatewayClientError {
            guard case .httpError(let statusCode, let message) = error else {
                XCTFail("Unexpected error variant: \(error)")
                return
            }
            XCTAssertEqual(statusCode, 503)
            XCTAssertTrue(message.contains("503 Service Unavailable"))
        }
    }

    func testDecodeDegradedHealthFields() throws {
        let raw = """
        {
          "status": "degraded",
          "service": "gemini-web-api",
          "version": "0.1.14",
          "client_initialized": false,
          "auth_status": "expired",
          "auth_reason": "cookie_expired",
          "web_task_approvals_enabled": true,
          "task_approval_watcher_running": false,
          "task_prefer_conversation_allow": true,
          "mac_app_approver_version": "0.1.4",
          "mac_app_approvals_enabled": false,
          "mac_app_ax_backend": "auto",
          "chat_only": false,
          "automatic_transport_fallback": false,
          "temporary_chat": true,
          "process_session_models": [],
          "process_session_max_prompt_bytes": 700000,
          "process_session_cooldowns": {},
          "auth_required": false,
          "prompt_cache_ttl_seconds": 3600,
          "sticky_sessions": 0,
          "sticky_chats": 0,
          "sticky_hits": 0,
          "sticky_misses": 0,
          "concurrency": {"max": 2, "active": 1, "queued": 2, "max_queue": null, "rejected": 0},
          "degraded_reasons": ["auth_expired", "queue_stalled"],
          "oldest_running_ms": 45200,
          "oldest_queued_ms": 18500
        }
        """
        let health = try JSONDecoder().decode(GatewayHealth.self, from: Data(raw.utf8))
        XCTAssertTrue(health.isDegraded)
        XCTAssertEqual(health.degradedReasons, ["auth_expired", "queue_stalled"])
        XCTAssertEqual(health.oldestRunningMs, 45200)
        XCTAssertEqual(health.oldestQueuedMs, 18500)
    }

    func testDecodeControlPlaneV11RetryAndModelConcurrencyFields() throws {
        let cfgJSON = """
        {
          "max_concurrency": 6, "max_queue": null, "queue_timeout_seconds": 0,
          "temporary_chat": true, "prompt_cache_ttl_seconds": 3600,
          "process_session_models": ["auto", "carbon", "helium", "neon"],
          "process_session_max_prompt_bytes": 700000, "chat_only": true,
          "web_task_approvals_enabled": true, "mac_app_approvals_enabled": false,
          "model_concurrency_limits": {"neon": 3, "carbon": 2}
        }
        """
        let cfg = try JSONDecoder().decode(GatewayRuntimeConfig.self, from: Data(cfgJSON.utf8))
        XCTAssertEqual(cfg.modelConcurrencyLimits, ["neon": 3, "carbon": 2])

        let reqJSON = """
        {
          "id": "req-cp11", "timestamp": 1700000001.0, "endpoint": "/v1/messages",
          "model": "gemini-4-helium", "thinking_level": "medium", "transport": "process_session",
          "temporary": true, "sticky_hit": false, "tools_count": 6, "tool_calls_count": 2,
          "input_tokens_est": 800, "output_tokens_est": 150, "cached_tokens_est": 0,
          "wait_ms": 5, "elapsed_ms": 4200, "status": "ok",
          "error_type": null, "error_code": null,
          "retry_count": 1, "retry_reason": "tool_amnesia"
        }
        """
        let rec = try JSONDecoder().decode(GatewayRequestRecord.self, from: Data(reqJSON.utf8))
        XCTAssertEqual(rec.retryCount, 1)
        XCTAssertEqual(rec.retryReason, "tool_amnesia")

        let countersJSON = """
        {
          "requests_total": 10, "requests_ok": 9, "requests_failed": 1,
          "sticky_hits": 6, "sticky_misses": 4, "tool_calls_total": 12,
          "input_tokens_est": 5000, "output_tokens_est": 1200, "cached_tokens_est": 2000,
          "total_elapsed_ms": 30000, "avg_latency_ms": 3000,
          "tool_amnesia_retries": 2, "canned_refusal_retries": 1
        }
        """
        let counters = try JSONDecoder().decode(UsageCounters.self, from: Data(countersJSON.utf8))
        XCTAssertEqual(counters.toolAmnesiaRetries, 2)
        XCTAssertEqual(counters.cannedRefusalRetries, 1)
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
}

private final class StubURLProtocol: URLProtocol, @unchecked Sendable {
    nonisolated(unsafe) static var handler: (@Sendable (URLRequest) throws -> (HTTPURLResponse, Data))?

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let handler = Self.handler else {
            client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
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
