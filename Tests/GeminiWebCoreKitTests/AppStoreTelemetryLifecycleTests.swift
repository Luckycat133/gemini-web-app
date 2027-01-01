import Foundation
import XCTest
@testable import GeminiWebCoreKit

final class AppStoreTelemetryLifecycleTests: XCTestCase {
    private var defaults: UserDefaults!
    private var tempDir: URL!

    override func setUpWithError() throws {
        defaults = InMemoryUserDefaults()
        tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("appstore-telemetry-lc-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        defaults = nil
        if let tempDir {
            try? FileManager.default.removeItem(at: tempDir)
        }
    }

    private static func waitForSemaphore(_ semaphore: DispatchSemaphore, timeoutSeconds: TimeInterval = 5) async -> Bool {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                continuation.resume(returning: semaphore.wait(timeout: .now() + timeoutSeconds) == .success)
            }
        }
    }

    @MainActor
    func testRefreshFastTelemetryDoesNotFlicker401Error() async {
        final class AuthState: @unchecked Sendable {
            static let shared = AuthState()
            let queuePaused = DispatchSemaphore(value: 0)
            let releaseQueue = DispatchSemaphore(value: 0)
            private let lock = NSLock()
            private var _return401 = true
            private var _pauseQueueOnce = false
            var return401: Bool {
                get { lock.lock(); defer { lock.unlock() }; return _return401 }
                set { lock.lock(); _return401 = newValue; lock.unlock() }
            }
            var pauseQueueOnce: Bool {
                get { lock.lock(); defer { lock.unlock() }; return _pauseQueueOnce }
                set { lock.lock(); _pauseQueueOnce = newValue; lock.unlock() }
            }
            func consumePauseQueue() -> Bool {
                lock.lock(); defer { lock.unlock() }
                if _pauseQueueOnce {
                    _pauseQueueOnce = false
                    return true
                }
                return false
            }
        }
        final class Auth401URLProtocol: URLProtocol, @unchecked Sendable {
            override class func canInit(with request: URLRequest) -> Bool { true }
            override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
            override func startLoading() {
                let path = request.url?.path ?? ""
                let (code, body): (Int, String)
                if path == "/health" {
                    code = 200
                    body = """
                    {
                      "status": "ok", "service": "gemini-web-api", "version": "0.1.14",
                      "client_initialized": true, "auth_status": "ready", "auth_reason": null,
                      "web_task_approvals_enabled": true, "task_approval_watcher_running": false,
                      "task_prefer_conversation_allow": true, "mac_app_approver_version": "0.1.5",
                      "mac_app_approvals_enabled": false, "mac_app_ax_backend": "auto",
                      "chat_only": false, "automatic_transport_fallback": false, "temporary_chat": false,
                      "process_session_models": [], "process_session_max_prompt_bytes": 48000,
                      "process_session_cooldowns": {}, "auth_required": true,
                      "prompt_cache_ttl_seconds": 3600, "sticky_sessions": 0, "sticky_chats": 0,
                      "sticky_hits": 0, "sticky_misses": 0,
                      "concurrency": {"max": 2, "active": 0, "queued": 0, "max_queue": null, "rejected": 0}
                    }
                    """
                } else {
                    if path == "/v1/gateway/queue", AuthState.shared.consumePauseQueue() {
                        AuthState.shared.queuePaused.signal()
                        _ = AuthState.shared.releaseQueue.wait(timeout: .now() + 5)
                    }
                    if AuthState.shared.return401 {
                        code = 401
                        body = #"{"error":{"message":"Unauthorized"}}"#
                    } else if path == "/v1/gateway/queue" {
                        code = 200
                        body = #"{"concurrency":{"max":2,"active":0,"queued":0,"max_queue":null,"rejected":0},"running":[],"queued":[]}"#
                    } else if path == "/v1/gateway/config" {
                        code = 200
                        body = #"{"max_concurrency":2,"max_queue":null,"queue_timeout_seconds":0,"temporary_chat":false,"prompt_cache_ttl_seconds":3600,"process_session_models":[],"process_session_max_prompt_bytes":48000,"chat_only":false,"web_task_approvals_enabled":true,"mac_app_approvals_enabled":false}"#
                    } else if path == "/v1/gateway/stats" {
                        code = 200
                        body = #"{"uptime_seconds":10,"concurrency":{"max":2,"active":0,"queued":0,"max_queue":null,"rejected":0},"sticky":{"sessions":0,"chats":0,"hits":0,"misses":0,"hit_rate":0},"totals":{"requests_total":0,"requests_ok":0,"requests_failed":0,"avg_latency_ms":0,"input_tokens_est":0,"output_tokens_est":0,"cached_tokens_est":0,"sticky_hit_rate":0},"by_model":{},"process_session_cooldowns":{}}"#
                    } else {
                        code = 200
                        body = #"{"count":0,"requests":[]}"#
                    }
                }
                let resp = HTTPURLResponse(url: request.url!, statusCode: code, httpVersion: nil, headerFields: nil)!
                client?.urlProtocol(self, didReceive: resp, cacheStoragePolicy: .notAllowed)
                client?.urlProtocol(self, didLoad: Data(body.utf8))
                client?.urlProtocolDidFinishLoading(self)
            }
            override func stopLoading() {}
        }

        AuthState.shared.return401 = true
        AuthState.shared.pauseQueueOnce = false

        let cfg = URLSessionConfiguration.ephemeral
        cfg.protocolClasses = [Auth401URLProtocol.self]
        let session = URLSession(configuration: cfg)
        let cfgURL = tempDir.appendingPathComponent("approver.json")
        let store = AppStore(
            approverStore: ApproverConfigStore(configURL: cfgURL),
            urlSession: session,
            userDefaults: defaults
        )

        await store.refreshFastTelemetry()
        XCTAssertTrue(store.lastError?.contains("401") == true)
        XCTAssertTrue(store.lastErrorRequiresSettings)
        XCTAssertFalse(store.lastError?.contains("Permissions & Auth") == true)

        AuthState.shared.pauseQueueOnce = true
        let secondPoll = Task { await store.refreshFastTelemetry() }
        let paused = await Self.waitForSemaphore(AuthState.shared.queuePaused)
        XCTAssertTrue(paused)
        XCTAssertTrue(store.lastError?.contains("401") == true, "401 banner must not flicker to nil after /health")

        AuthState.shared.releaseQueue.signal()
        await secondPoll.value
        XCTAssertTrue(store.lastError?.contains("401") == true)
        XCTAssertTrue(store.lastErrorRequiresSettings)

        AuthState.shared.return401 = false
        await store.refreshFastTelemetry()
        XCTAssertNil(store.lastError)
        XCTAssertFalse(store.lastErrorRequiresSettings)
    }

    @MainActor
    func testRefreshQuotaDoesNotWriteStaleDataOrErrorAfterOfflineTransition() async {
        final class OfflineQuotaState: @unchecked Sendable {
            static let shared = OfflineQuotaState()
            let requestEntered = DispatchSemaphore(value: 0)
            let releaseRequest = DispatchSemaphore(value: 0)
            private let lock = NSLock()
            private var _shouldFail = false
            var shouldFail: Bool {
                get { lock.lock(); defer { lock.unlock() }; return _shouldFail }
                set { lock.lock(); _shouldFail = newValue; lock.unlock() }
            }
        }
        final class OfflineQuotaURLProtocol: URLProtocol, @unchecked Sendable {
            override class func canInit(with request: URLRequest) -> Bool { true }
            override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
            override func startLoading() {
                OfflineQuotaState.shared.requestEntered.signal()
                _ = OfflineQuotaState.shared.releaseRequest.wait(timeout: .now() + 5)
                if OfflineQuotaState.shared.shouldFail {
                    client?.urlProtocol(self, didFailWithError: URLError(.cannotConnectToHost))
                    return
                }
                let body = #"{"ok": true, "data": {"ai_credits_remaining": 4200}, "error": null}"#, resp = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
                client?.urlProtocol(self, didReceive: resp, cacheStoragePolicy: .notAllowed)
                client?.urlProtocol(self, didLoad: Data(body.utf8))
                client?.urlProtocolDidFinishLoading(self)
            }
            override func stopLoading() {}
        }

        let cfg = URLSessionConfiguration.ephemeral
        cfg.protocolClasses = [OfflineQuotaURLProtocol.self]
        let session = URLSession(configuration: cfg)
        let cfgURL = tempDir.appendingPathComponent("approver.json")
        let store = AppStore(
            approverStore: ApproverConfigStore(configURL: cfgURL),
            urlSession: session,
            userDefaults: defaults
        )

        OfflineQuotaState.shared.shouldFail = false
        store.isGatewayOnline = true
        let successTask = Task { await store.refreshQuota() }
        let entered1 = await Self.waitForSemaphore(OfflineQuotaState.shared.requestEntered)
        XCTAssertTrue(entered1)
        store.isGatewayOnline = false
        OfflineQuotaState.shared.releaseRequest.signal()
        await successTask.value
        XCTAssertNil(store.quota)

        OfflineQuotaState.shared.shouldFail = true
        store.isGatewayOnline = true
        let errorTask = Task { await store.refreshQuota() }
        let entered2 = await Self.waitForSemaphore(OfflineQuotaState.shared.requestEntered)
        XCTAssertTrue(entered2)
        store.isGatewayOnline = false
        OfflineQuotaState.shared.releaseRequest.signal()
        await errorTask.value
        XCTAssertNil(store.quota)
    }

    @MainActor
    func testRefreshHealthOnlyUpdatesHealthWithoutQueueOrStats() async {
        final class HealthOnlyRegistry: @unchecked Sendable {
            static let shared = HealthOnlyRegistry()
            private let lock = NSLock()
            private var paths: [String] = []
            func record(_ path: String) {
                lock.lock(); paths.append(path); lock.unlock()
            }
            func allPaths() -> [String] {
                lock.lock(); defer { lock.unlock() }; return paths
            }
        }
        final class HealthOnlyURLProtocol: URLProtocol, @unchecked Sendable {
            override class func canInit(with request: URLRequest) -> Bool { true }
            override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
            override func startLoading() {
                let path = request.url?.path ?? ""
                HealthOnlyRegistry.shared.record(path)
                let body = """
                {
                  "status": "ok", "service": "gemini-web-api", "version": "0.1.24",
                  "client_initialized": true, "auth_status": "ready", "auth_reason": null,
                  "web_task_approvals_enabled": true, "task_approval_watcher_running": false,
                  "task_prefer_conversation_allow": true, "mac_app_approver_version": "0.1.5",
                  "mac_app_approvals_enabled": false, "mac_app_ax_backend": "auto",
                  "chat_only": false, "automatic_transport_fallback": false, "temporary_chat": false,
                  "process_session_models": [], "process_session_max_prompt_bytes": 48000,
                  "process_session_cooldowns": {}, "auth_required": false,
                  "prompt_cache_ttl_seconds": 3600, "sticky_sessions": 0, "sticky_chats": 0,
                  "sticky_hits": 0, "sticky_misses": 0,
                  "concurrency": {"max": 2, "active": 0, "queued": 0, "max_queue": null, "rejected": 0}
                }
                """
                let resp = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
                client?.urlProtocol(self, didReceive: resp, cacheStoragePolicy: .notAllowed)
                client?.urlProtocol(self, didLoad: Data(body.utf8))
                client?.urlProtocolDidFinishLoading(self)
            }
            override func stopLoading() {}
        }

        let cfg = URLSessionConfiguration.ephemeral
        cfg.protocolClasses = [HealthOnlyURLProtocol.self]
        let session = URLSession(configuration: cfg)
        let cfgURL = tempDir.appendingPathComponent("approver.json")
        let store = AppStore(
            approverStore: ApproverConfigStore(configURL: cfgURL),
            urlSession: session,
            userDefaults: defaults
        )
        await store.refreshHealthOnly()
        XCTAssertTrue(store.isGatewayOnline)
        XCTAssertEqual(store.health?.version, "0.1.24")
        XCTAssertNotNil(store.lastUpdatedAt)
        XCTAssertNil(store.queue)
        XCTAssertNil(store.stats)
        XCTAssertEqual(HealthOnlyRegistry.shared.allPaths(), ["/health"])
    }

    @MainActor
    func testRequestsErrorPopulatedOnFailureAndClearedOnSuccess() async {
        final class ReqErrRegistry: @unchecked Sendable {
            static let shared = ReqErrRegistry()
            private let lock = NSLock()
            private var failRequests = true
            func setFail(_ v: Bool) { lock.lock(); failRequests = v; lock.unlock() }
            func shouldFail() -> Bool { lock.lock(); defer { lock.unlock() }; return failRequests }
        }
        final class ReqErrURLProtocol: URLProtocol, @unchecked Sendable {
            override class func canInit(with request: URLRequest) -> Bool { true }
            override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
            override func startLoading() {
                let path = request.url?.path ?? ""
                if path == "/health" {
                    let body = """
                    {"status":"ok","service":"gemini-web-api","version":"0.1.37","client_initialized":true,"auth_status":"ready","web_task_approvals_enabled":true,"task_approval_watcher_running":false,"task_prefer_conversation_allow":true,"mac_app_approvals_enabled":false,"chat_only":false,"automatic_transport_fallback":false,"temporary_chat":false,"process_session_models":[],"process_session_max_prompt_bytes":48000,"process_session_cooldowns":{},"auth_required":false,"prompt_cache_ttl_seconds":3600,"sticky_sessions":0,"sticky_chats":0,"sticky_hits":0,"sticky_misses":0,"concurrency":{"max":2,"active":0,"queued":0,"max_queue":null,"rejected":0}}
                    """
                    let resp = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
                    client?.urlProtocol(self, didReceive: resp, cacheStoragePolicy: .notAllowed)
                    client?.urlProtocol(self, didLoad: Data(body.utf8))
                    client?.urlProtocolDidFinishLoading(self)
                    return
                }
                if path == "/v1/gateway/requests", ReqErrRegistry.shared.shouldFail() {
                    let resp = HTTPURLResponse(url: request.url!, statusCode: 500, httpVersion: nil, headerFields: nil)!
                    client?.urlProtocol(self, didReceive: resp, cacheStoragePolicy: .notAllowed)
                    client?.urlProtocol(self, didLoad: Data(#"{"error":{"message":"db locked"}}"#.utf8))
                    client?.urlProtocolDidFinishLoading(self)
                    return
                }
                let resp = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
                let body = path == "/v1/gateway/requests" ? "{\"count\":0,\"requests\":[]}" : "{}"
                client?.urlProtocol(self, didReceive: resp, cacheStoragePolicy: .notAllowed)
                client?.urlProtocol(self, didLoad: Data(body.utf8))
                client?.urlProtocolDidFinishLoading(self)
            }
            override func stopLoading() {}
        }
        ReqErrRegistry.shared.setFail(true)
        let cfg = URLSessionConfiguration.ephemeral
        cfg.protocolClasses = [ReqErrURLProtocol.self]
        let store = AppStore(urlSession: URLSession(configuration: cfg), userDefaults: defaults)
        await store.refreshFastTelemetry()
        XCTAssertNotNil(store.requestsError)
        ReqErrRegistry.shared.setFail(false)
        await store.refreshFastTelemetry()
        XCTAssertNil(store.requestsError)
    }

    @MainActor
    func testFastPollSkipsSteadyStateConfigAndMenuBarRefreshIsLightweight() async {
        final class PollCounterState: @unchecked Sendable {
            static let shared = PollCounterState()
            private let lock = NSLock()
            private var counts: [String: Int] = [:]

            func reset() {
                lock.lock(); defer { lock.unlock() }
                counts = [:]
            }
            func record(_ path: String) {
                lock.lock(); defer { lock.unlock() }
                counts[path, default: 0] += 1
            }
            func count(_ path: String) -> Int {
                lock.lock(); defer { lock.unlock() }
                return counts[path, default: 0]
            }
        }

        final class PollCounterProtocol: URLProtocol, @unchecked Sendable {
            override class func canInit(with request: URLRequest) -> Bool { true }
            override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
            override func startLoading() {
                let path = request.url?.path ?? ""
                PollCounterState.shared.record(path)
                let body: String
                switch path {
                case "/health":
                    body = #"{"status":"ok","service":"gemini-web-api","version":"0.1.43","client_initialized":true,"auth_status":"ok","auth_reason":null,"web_task_approvals_enabled":true,"task_approval_watcher_running":true,"task_prefer_conversation_allow":true,"mac_app_approver_version":"0.1.17","mac_app_approvals_enabled":true,"mac_app_ax_backend":"native","chat_only":false,"automatic_transport_fallback":true,"temporary_chat":true,"process_session_models":[],"process_session_max_prompt_bytes":48000,"process_session_cooldowns":{},"auth_required":false,"prompt_cache_ttl_seconds":3600,"sticky_sessions":1,"sticky_chats":1,"sticky_hits":5,"sticky_misses":2,"concurrency":{"max":3,"active":1,"queued":0,"max_queue":16,"rejected":0}}"#
                case "/v1/gateway/queue":
                    body = #"{"concurrency":{"max":3,"active":1,"queued":0,"max_queue":16,"rejected":0},"running":[],"queued":[]}"#
                case "/v1/gateway/config":
                    body = #"{"max_concurrency":3,"max_queue":16,"queue_timeout_seconds":30,"temporary_chat":true,"prompt_cache_ttl_seconds":3600,"process_session_models":[],"process_session_max_prompt_bytes":48000,"chat_only":false,"web_task_approvals_enabled":true,"mac_app_approvals_enabled":true}"#
                case "/v1/gateway/stats":
                    body = #"{"started_at":1700000000,"uptime_seconds":60,"version":"0.1.43","concurrency":{"max":3,"active":1,"queued":0,"max_queue":16,"rejected":0},"sticky":{"sessions":1,"chats":1,"hits":5,"misses":2,"ttl_seconds":3600},"totals":{"requests_total":7,"requests_ok":7,"requests_failed":0,"sticky_hits":5,"sticky_misses":2,"tool_calls_total":2,"input_tokens_est":100,"output_tokens_est":50,"cached_tokens_est":40,"total_elapsed_ms":7000,"avg_latency_ms":1000,"avg_ttft_ms":350,"tool_amnesia_retries":1,"canned_refusal_retries":0},"by_model":{},"process_session_cooldowns":{}}"#
                case "/v1/gateway/requests":
                    body = #"{"count":0,"requests":[]}"#
                default:
                    body = "{}"
                }
                let resp = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
                client?.urlProtocol(self, didReceive: resp, cacheStoragePolicy: .notAllowed)
                client?.urlProtocol(self, didLoad: Data(body.utf8))
                client?.urlProtocolDidFinishLoading(self)
            }
            override func stopLoading() {}
        }

        PollCounterState.shared.reset()
        let cfg = URLSessionConfiguration.ephemeral
        cfg.protocolClasses = [PollCounterProtocol.self]
        let cfgURL = tempDir.appendingPathComponent("approver.json")
        let store = AppStore(
            approverStore: ApproverConfigStore(configURL: cfgURL),
            urlSession: URLSession(configuration: cfg),
            userDefaults: defaults
        )

        // First fast poll populates runtimeConfig (1x config fetch).
        await store.refreshFastTelemetry()
        XCTAssertNotNil(store.runtimeConfig)
        XCTAssertEqual(PollCounterState.shared.count("/v1/gateway/config"), 1)
        XCTAssertEqual(PollCounterState.shared.count("/v1/gateway/requests"), 1)

        // Second fast poll skips /v1/gateway/config in steady state.
        await store.refreshFastTelemetry()
        XCTAssertEqual(PollCounterState.shared.count("/v1/gateway/config"), 1)
        XCTAssertEqual(PollCounterState.shared.count("/v1/gateway/stats"), 2)

        // Explicit slow-poll config refresh fetches /v1/gateway/config.
        await store.refreshRuntimeConfig()
        XCTAssertEqual(PollCounterState.shared.count("/v1/gateway/config"), 2)

        // Lightweight MenuBar refresh hits health+queue+stats only (never requests or config).
        await store.refreshMenuBarTelemetry()
        XCTAssertEqual(PollCounterState.shared.count("/v1/gateway/config"), 2)
        XCTAssertEqual(PollCounterState.shared.count("/v1/gateway/requests"), 2)
        XCTAssertEqual(PollCounterState.shared.count("/v1/gateway/stats"), 3)
        XCTAssertEqual(store.stats?.totals.avgTtftMs, 350)
    }

    @MainActor
    func testActiveLogSourceOnlyTailsSelectedLogWhileViewingLogs() async throws {
        let gwLog = tempDir.appendingPathComponent("gw.log")
        let apLog = tempDir.appendingPathComponent("ap.log")
        try "2027-01-01 21:00:00 INFO gateway: hello\n".write(to: gwLog, atomically: true, encoding: .utf8)
        try "[2027-01-01 21:00:01] [APPROVED] Allow once\n".write(to: apLog, atomically: true, encoding: .utf8)

        let tailer = LogTailer(gatewayLogURL: gwLog, approverLogURL: apLog)
        let store = AppStore(
            approverStore: ApproverConfigStore(configURL: tempDir.appendingPathComponent("approver.json")),
            logTailer: tailer,
            userDefaults: defaults
        )

        store.setActiveLogSource(.approver)
        store.setViewingLogs(true)
        await store.refreshLogs()

        XCTAssertEqual(tailer.diskReadCount(for: .approver), 1)
        XCTAssertEqual(tailer.diskReadCount(for: .gateway), 0)
        XCTAssertEqual(store.approverLogs.count, 1)
        XCTAssertTrue(store.gatewayLogs.isEmpty)
    }
}
