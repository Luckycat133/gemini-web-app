import Foundation
import Testing
@testable import GeminiWebCoreKit

struct GatewayClientTests {
    private func withClient(
        apiKey: String? = nil, maxBytes: Int = GatewayClient.defaultMaxResponseBytes,
        handler: @escaping TestHTTPProtocol.Handler,
        body: (GatewayClient) async throws -> Void
    ) async throws {
        let host = "gw-\(UUID().uuidString.lowercased()).localhost"
        let session = TestHTTPProtocol.makeSession(host: host, handler: handler)
        defer { TestHTTPProtocol.unregister(host: host) }
        try await body(GatewayClient(baseURL: URL(string: "http://\(host):18090")!, apiKey: apiKey, session: session, maxResponseBytes: maxBytes))
    }

    @Test
    func configPatchJSONSerializesQueueAndWebTaskFields() {
        let unbounded = GatewayConfigPatch(maxConcurrency: 3, maxQueue: nil, updateMaxQueue: true, queueTimeoutSeconds: 45).toJSONObject()
        #expect(unbounded["max_concurrency"] as? Int == 3)
        #expect(unbounded["max_queue"] is NSNull)
        #expect(unbounded["queue_timeout_seconds"] as? Double == 45)

        let omitted = GatewayConfigPatch(maxConcurrency: 2, maxQueue: 10, updateMaxQueue: false).toJSONObject()
        #expect(omitted["max_queue"] == nil)

        let webPatch = GatewayConfigPatch(webTaskApprovalsEnabled: false, taskPreferConversationAllow: true).toJSONObject()
        #expect(webPatch["web_task_approvals_enabled"] as? Bool == false)
        #expect(webPatch["task_prefer_conversation_allow"] as? Bool == true)
        #expect(webPatch["max_concurrency"] == nil)
    }

    @Test
    func fetchHealthModelsQueuePatchAndRequests() async throws {
        try await withClient(apiKey: "  secret-key  ") { req in
            switch (req.httpMethod, req.url?.path) {
            case ("GET", "/health"):
                #expect(req.value(forHTTPHeaderField: "Authorization") == "Bearer secret-key")
                return TestHelpers.httpResponse(req, body: TestHelpers.healthJSON(version: "0.1.9", stickyHits: 14))
            case ("GET", "/v1/models"):
                return TestHelpers.httpResponse(req, body: #"{"data":[{"id":"gemini-4-neon","name":"Gemini 4 Neon","effort_levels":["low","medium","high"],"upstream_model_id":"797f3d0293f288ad"},{"id":"gemini-4-helium","name":"Gemini 4 Helium","upstream_model_id":"56fdd199312815e2"}]}"#)
            case ("GET", "/v1/gateway/queue"):
                return TestHelpers.httpResponse(req, body: #"{"concurrency":{"max":2,"active":1,"queued":1,"max_queue":8,"rejected":0},"running":[{"id":"slot-1","endpoint":"/v1/messages","model":"gemini-4-neon","thinking_level":"medium","state":"running","enqueued_at":100,"started_at":100.2,"wait_ms":200,"elapsed_ms":1500}],"queued":[{"id":"slot-2","endpoint":"/v1/chat/completions","model":"gemini-4-carbon","thinking_level":"high","state":"queued","enqueued_at":101,"started_at":null,"wait_ms":700,"elapsed_ms":700}]}"#)
            case ("PATCH", "/v1/gateway/config"):
                let obj = try JSONSerialization.jsonObject(with: try #require(TestHelpers.readRequestBody(req))) as? [String: Any]
                if obj?["max_concurrency"] as? Int == 99 {
                    return TestHelpers.httpResponse(req, code: 400, body: #"{"error":{"message":"max_concurrency must be between 1 and 16"}}"#)
                }
                #expect(obj?["max_queue"] is NSNull)
                return TestHelpers.httpResponse(req, body: TestHelpers.defaultConfigJSON.replacingOccurrences(of: "\"max_concurrency\":2", with: "\"max_concurrency\":4"))
            case ("GET", "/v1/gateway/requests"):
                let q = Dictionary(uniqueKeysWithValues: (URLComponents(url: req.url!, resolvingAgainstBaseURL: false)?.queryItems ?? []).map { ($0.name, $0.value ?? "") })
                #expect(q["limit"] == "200" && q["model"] == "gemini-4-neon" && q["status"] == "error")
                return TestHelpers.httpResponse(req, body: #"{"count":1,"requests":[{"id":"req-1","timestamp":1700000000,"endpoint":"/v1/messages","model":"gemini-4-neon","thinking_level":"medium","transport":"chat","temporary":false,"sticky_hit":true,"tools_count":4,"tool_calls_count":1,"input_tokens_est":500,"output_tokens_est":120,"cached_tokens_est":400,"wait_ms":10,"elapsed_ms":2300,"status":"error","error_type":"upstream_error","error_code":"502"}]}"#)
            default:
                return TestHelpers.httpResponse(req, code: 404, body: "{}")
            }
        } body: { client in
            let health = try await client.fetchHealth()
            #expect(health.status == "ok" && health.version == "0.1.9" && health.stickyHits == 14 && health.concurrency.maxQueue == nil)

            #expect(try await client.fetchModels() == ["gemini-4-neon", "gemini-4-helium"])
            let entries = try await client.fetchModelEntries()
            #expect(entries.first?.name == "Gemini 4 Neon" && entries.last?.upstreamModelId == "56fdd199312815e2")

            let queue = try await client.fetchQueue()
            #expect(queue.running.count == 1 && queue.queued.first?.model == "gemini-4-carbon")

            let updated = try await client.patchConfig(GatewayConfigPatch(maxConcurrency: 4, maxQueue: nil, updateMaxQueue: true))
            #expect(updated.maxConcurrency == 4 && updated.maxQueue == nil)

            let reqs = try await client.fetchRequests(limit: 999, model: "gemini-4-neon", status: "error")
            #expect(reqs.count == 1 && reqs.requests.first?.errorCode == "502")

            do {
                _ = try await client.patchConfig(GatewayConfigPatch(maxConcurrency: 99))
                Issue.record("Expected HTTP 400")
            } catch let GatewayClientError.httpError(code, msg) {
                #expect(code == 400 && msg == "max_concurrency must be between 1 and 16")
            }
        }
    }

    @Test
    func fetchQuotaSchemas503AndTimeout() async throws {
        // Flexible list schema + live current_5h/weekly/ai_credits schema
        try await withClient { req in
            #expect(req.timeoutInterval >= 25)
            return TestHelpers.httpResponse(req, body: #"{"ok":true,"data":{"tier":{"id":"ultra","label":"Google AI Ultra"},"ai_credits_remaining":12500,"current_5h":{"remaining_credits":420,"total_credits":500,"usage_percentage":16.0,"reset_at":"2026-12-17T10:00:00Z"},"weekly":{"remaining_credits":3200,"total_credits":4000,"usage_percentage":20.0}}}"#)
        } body: { client in
            let q = try await client.fetchQuota()
            #expect(q.ok && q.tier == "Google AI Ultra" && q.aiCreditsRemaining == 12500 && q.buckets.count == 3)
            #expect(q.buckets[0].id == "current_5h" && q.buckets[0].remaining == 420 && q.buckets[0].usagePercentage == 16.0)
            #expect(q.buckets[1].id == "weekly" && q.buckets[2].id == "ai_credits")
        }

        // Legacy list schema
        try await withClient { req in
            TestHelpers.httpResponse(req, body: #"{"ok":true,"data":{"account":{"tier":{"label":"Google AI Ultra"}},"abuse_status":"CLEAN","quotas":[{"label":"Pro Thinking","remaining":85,"limit":100,"reset_at":"2026-12-16T08:00:00Z"}]}}"#)
        } body: { client in
            let q = try await client.fetchQuota()
            #expect(q.tier == "Google AI Ultra" && q.abuseStatus == "CLEAN" && q.buckets.first?.remaining == 85)
        }

        // HTTP 503 JSON error, 503 claiming ok=true, and non-JSON HTML 503
        try await withClient { req in
            TestHelpers.httpResponse(req, code: 503, body: #"{"ok":false,"data":null,"error":"Gemini session cookies expired"}"#)
        } body: { client in
            let q = try await client.fetchQuota()
            #expect(!q.ok && q.buckets.isEmpty && q.error == "Gemini session cookies expired")
        }

        try await withClient { req in
            TestHelpers.httpResponse(req, code: 503, body: #"{"ok":true,"data":{"ai_credits_remaining":500},"error":null}"#)
        } body: { client in
            let q = try await client.fetchQuota()
            #expect(!q.ok && q.error == "Gateway HTTP 503" && q.aiCreditsRemaining == 500)
        }

        try await withClient { req in
            if req.url?.path == "/health" {
                return TestHelpers.httpResponse(req, code: 503, body: #"{"error":{"message":"Chat retries paused","retry_cooldown_seconds":120,"hint":"Switch model or wait"}}"#)
            }
            return TestHelpers.httpResponse(req, code: 503, body: "<html><body>503 Service Unavailable</body></html>")
        } body: { client in
            do { _ = try await client.fetchQuota(); Issue.record("Expected 503 error") }
            catch let GatewayClientError.httpError(code, msg) { #expect(code == 503 && msg.contains("503 Service Unavailable")) }
            do { _ = try await client.fetchHealth(); Issue.record("Expected 503 error") }
            catch let GatewayClientError.httpError(code, msg) { #expect(code == 503 && msg.contains("cooldown 120s") && msg.contains("Switch model or wait")) }
        }
    }

    @Test
    func urlAllowlistAndResponseSizeCap() async throws {
        for allowed in ["http://127.0.0.1:18090", "https://example.com", "http://10.0.0.5:18090", "http://192.168.1.50:18090", "http://mac-studio.local:18090"] {
            #expect(GatewayClient.isAllowedGatewayURL(URL(string: allowed)!))
        }
        for blocked in ["http://example.com:18090", "file:///etc/passwd"] {
            #expect(!GatewayClient.isAllowedGatewayURL(URL(string: blocked)!))
        }
        try await withClient(maxBytes: 1024) { req in
            (HTTPURLResponse(url: req.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!, Data(repeating: 0x41, count: 2048))
        } body: { client in
            do { _ = try await client.fetchHealth(); Issue.record("Expected responseTooLarge") }
            catch let GatewayClientError.responseTooLarge(limit) { #expect(limit == 1024) }
        }
    }

    @Test
    func decodesHealthGuardsDegradedReasonsAndControlPlaneFields() throws {
        let extra = """
        "web_task_approvals":{"enabled":true,"watcher_running":true,"prefer_conversation_allow":true,"last_scan_at":1797435000.5,"active_tasks":2,"approved_total":5,"recent_approvals":[{"chat_id":"c_abc123","timestamp":1797434990.0}]},
        "quota_reserve":{"enabled":true,"reserve_percent":10.0,"protected":true,"remaining_percent":8.5,"reset_at":"2027-01-02T05:00:00Z"},
        "account_abuse_guard":{"checked":true,"is_clean":false,"status_code":429,"signal":"rate_limit_burst","paused":true,"pause_reason":"upstream_429","pause_remaining_seconds":45,"upstream_block_streak":2},
        "oldest_running_ms":45200,"oldest_queued_ms":18500
        """
        let h = try JSONDecoder().decode(GatewayHealth.self, from: Data(TestHelpers.healthJSON(status: "degraded", degradedReasons: ["auth_expired", "queue_stalled"], extraFields: extra).utf8))
        #expect(h.isDegraded && h.degradedReasons == ["auth_expired", "queue_stalled"] && h.oldestRunningMs == 45200 && h.oldestQueuedMs == 18500)
        #expect(h.webTaskApprovals?.activeTasks == 2 && h.webTaskApprovals?.recentApprovals.first?.chatId == "c_abc123")
        #expect(h.quotaReserve?.protected == true && h.quotaReserve?.remainingPercent == 8.5)
        #expect(h.accountAbuseGuard?.needsAttention == true && h.accountAbuseGuard?.pauseRemainingSeconds == 45)
        #expect(!AccountAbuseGuardSnapshot(checked: true, isClean: true, paused: false, upstreamBlockStreak: 0).needsAttention)

        let cfg = try JSONDecoder().decode(GatewayRuntimeConfig.self, from: Data(#"{"max_concurrency":6,"queue_timeout_seconds":0,"temporary_chat":true,"prompt_cache_ttl_seconds":3600,"process_session_models":["neon"],"process_session_max_prompt_bytes":700000,"chat_only":true,"web_task_approvals_enabled":true,"mac_app_approvals_enabled":false,"model_concurrency_limits":{"neon":3,"carbon":2}}"#.utf8))
        #expect(cfg.modelConcurrencyLimits == ["neon": 3, "carbon": 2])

        let rec = try JSONDecoder().decode(GatewayRequestRecord.self, from: Data(#"{"id":"req-cp11","timestamp":1700000001,"endpoint":"/v1/messages","model":"gemini-4-helium","thinking_level":"medium","transport":"process_session","temporary":true,"sticky_hit":false,"tools_count":6,"tool_calls_count":2,"input_tokens_est":800,"output_tokens_est":150,"cached_tokens_est":0,"wait_ms":5,"elapsed_ms":4200,"status":"ok","retry_count":1,"retry_reason":"tool_amnesia"}"#.utf8))
        #expect(rec.retryCount == 1 && rec.retryReason == "tool_amnesia")

        let cnt = try JSONDecoder().decode(UsageCounters.self, from: Data(#"{"requests_total":10,"requests_ok":9,"requests_failed":1,"sticky_hits":6,"sticky_misses":4,"tool_calls_total":12,"input_tokens_est":5000,"output_tokens_est":1200,"cached_tokens_est":2000,"total_elapsed_ms":30000,"avg_latency_ms":3000,"tool_amnesia_retries":2,"canned_refusal_retries":1}"#.utf8))
        #expect(cnt.toolAmnesiaRetries == 2 && cnt.cannedRefusalRetries == 1)
    }
}
