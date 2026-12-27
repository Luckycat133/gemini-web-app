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

final class GatewayClientQuotaAndControlPlaneTests: XCTestCase {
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
}


final class StubURLProtocol: URLProtocol, @unchecked Sendable {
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
