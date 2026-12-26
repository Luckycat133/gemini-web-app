import Foundation
import XCTest
@testable import GeminiWebCoreKit

final class AppStoreTests: XCTestCase {
    private static let testSuiteName = "com.gemini-web-mcp.studio.tests"
    private var defaults: UserDefaults!
    private var tempDir: URL!

    override func setUpWithError() throws {
        defaults = UserDefaults(suiteName: Self.testSuiteName)!
        defaults.removePersistentDomain(forName: Self.testSuiteName)
        tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("appstore-tests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        defaults?.removePersistentDomain(forName: Self.testSuiteName)
        CFPreferencesAppSynchronize(Self.testSuiteName as CFString)
        let plistURL = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Preferences/\(Self.testSuiteName).plist")
        try? FileManager.default.removeItem(at: plistURL)
        if let tempDir {
            try? FileManager.default.removeItem(at: tempDir)
        }
    }

    func testGatewayURLValidation() {
        XCTAssertTrue(AppStore.isValidGatewayURL("http://127.0.0.1:18090"))
        XCTAssertTrue(AppStore.isValidGatewayURL("https://gateway.example.com/api"))
        XCTAssertTrue(AppStore.isValidGatewayURL("  http://localhost:9000  "))

        XCTAssertFalse(AppStore.isValidGatewayURL(""))
        XCTAssertFalse(AppStore.isValidGatewayURL("   "))
        XCTAssertFalse(AppStore.isValidGatewayURL("127.0.0.1:18090"))
        XCTAssertFalse(AppStore.isValidGatewayURL("ftp://127.0.0.1:18090"))
        XCTAssertFalse(AppStore.isValidGatewayURL("http://"))
        XCTAssertFalse(AppStore.isValidGatewayURL("https:///path-only"))
        XCTAssertFalse(AppStore.isValidGatewayURL("http://127.0.0.1:notaport"))
    }

    @MainActor
    func testInvalidGatewayURLIsNotPersistedToUserDefaults() {
        let cfgURL = tempDir.appendingPathComponent("approver.json")
        let store = AppStore(
            approverStore: ApproverConfigStore(configURL: cfgURL),
            userDefaults: defaults
        )

        store.gatewayBaseURL = "http://127.0.0.1:19090"
        XCTAssertEqual(defaults.string(forKey: "gemini_web_studio.gateway_base_url"), "http://127.0.0.1:19090")

        // Setting invalid URLs must not overwrite persisted valid URL
        store.gatewayBaseURL = "ftp://invalid.example.com"
        XCTAssertEqual(defaults.string(forKey: "gemini_web_studio.gateway_base_url"), "http://127.0.0.1:19090")

        store.gatewayBaseURL = "not-a-url"
        XCTAssertEqual(defaults.string(forKey: "gemini_web_studio.gateway_base_url"), "http://127.0.0.1:19090")

        // Re-initializing reads the last valid persisted URL
        let reloaded = AppStore(
            approverStore: ApproverConfigStore(configURL: cfgURL),
            userDefaults: defaults
        )
        XCTAssertEqual(reloaded.gatewayBaseURL, "http://127.0.0.1:19090")
    }

    @MainActor
    func testInitFallsBackToDefaultWhenUserDefaultsContainsInvalidURL() {
        let cfgURL = tempDir.appendingPathComponent("approver.json")
        defaults.set("javascript:alert(1)", forKey: "gemini_web_studio.gateway_base_url")

        let store = AppStore(
            approverStore: ApproverConfigStore(configURL: cfgURL),
            userDefaults: defaults
        )
        XCTAssertEqual(store.gatewayBaseURL, "http://127.0.0.1:18090")
    }

    @MainActor
    func testFirstRunNoticeDefaultsFalseAndPersistsTrueAfterDismiss() {
        let cfgURL = tempDir.appendingPathComponent("approver.json")
        let store = AppStore(
            approverStore: ApproverConfigStore(configURL: cfgURL),
            userDefaults: defaults
        )
        XCTAssertFalse(store.firstRunNoticeDismissed)
        XCTAssertFalse(defaults.bool(forKey: AppStore.firstRunNoticeDismissedKey))

        store.dismissFirstRunNotice()
        XCTAssertTrue(store.firstRunNoticeDismissed)
        XCTAssertTrue(defaults.bool(forKey: AppStore.firstRunNoticeDismissedKey))

        let reloaded = AppStore(
            approverStore: ApproverConfigStore(configURL: cfgURL),
            userDefaults: defaults
        )
        XCTAssertTrue(reloaded.firstRunNoticeDismissed)
    }

    func testAppLanguageModeSystemResolution() {
        XCTAssertEqual(AppLanguageMode.system.resolved(preferredLanguages: ["zh-Hans-CN", "en-US"]), .zhHans)
        XCTAssertEqual(AppLanguageMode.system.resolved(preferredLanguages: ["zh-Hant-TW", "en-US"]), .zhHant)
        XCTAssertEqual(AppLanguageMode.system.resolved(preferredLanguages: ["en-US", "zh-Hans-CN"]), .en)
        XCTAssertEqual(AppLanguageMode.system.resolved(preferredLanguages: ["ja-JP"]), .ja)
        XCTAssertEqual(AppLanguageMode.system.resolved(preferredLanguages: ["ko-KR"]), .ko)
        XCTAssertEqual(AppLanguageMode.system.resolved(preferredLanguages: ["es-MX"]), .es)
        XCTAssertEqual(AppLanguageMode.system.resolved(preferredLanguages: ["fr-FR"]), .en)
        XCTAssertEqual(AppLanguageMode.system.resolved(preferredLanguages: []), .en)
    }

    @MainActor
    func testRefreshQuotaSurfacesHTTP503ErrorOnQuotaSummary() async {
        final class Quota503URLProtocol: URLProtocol, @unchecked Sendable {
            override class func canInit(with request: URLRequest) -> Bool { true }
            override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
            override func startLoading() {
                let body = #"{"ok": false, "data": null, "error": "Quota backend unavailable"}"#
                let resp = HTTPURLResponse(url: request.url!, statusCode: 503, httpVersion: nil, headerFields: nil)!
                client?.urlProtocol(self, didReceive: resp, cacheStoragePolicy: .notAllowed)
                client?.urlProtocol(self, didLoad: Data(body.utf8))
                client?.urlProtocolDidFinishLoading(self)
            }
            override func stopLoading() {}
        }

        let cfg = URLSessionConfiguration.ephemeral
        cfg.protocolClasses = [Quota503URLProtocol.self]
        let session = URLSession(configuration: cfg)
        let cfgURL = tempDir.appendingPathComponent("approver.json")

        let store = AppStore(
            approverStore: ApproverConfigStore(configURL: cfgURL),
            urlSession: session,
            userDefaults: defaults
        )
        store.isGatewayOnline = true
        await store.refreshQuota()

        XCTAssertEqual(store.quota?.ok, false)
        XCTAssertEqual(store.quota?.error, "Quota backend unavailable")
    }

    @MainActor
    func testChangingGatewayBaseURLClearsTelemetryState() {
        let cfgURL = tempDir.appendingPathComponent("approver.json")
        let store = AppStore(
            approverStore: ApproverConfigStore(configURL: cfgURL),
            userDefaults: defaults
        )
        store.isGatewayOnline = true
        store.quota = QuotaSummary(ok: true, tier: "Ultra", abuseStatus: nil, buckets: [], error: nil, aiCreditsRemaining: 500)

        store.gatewayBaseURL = "http://127.0.0.1:19999"

        XCTAssertFalse(store.isGatewayOnline)
        XCTAssertNil(store.health)
        XCTAssertNil(store.queue)
        XCTAssertNil(store.runtimeConfig)
        XCTAssertNil(store.stats)
        XCTAssertTrue(store.recentRequests.isEmpty)
        XCTAssertNil(store.quota)
    }

    private static func waitForSemaphore(_ semaphore: DispatchSemaphore, timeoutSeconds: TimeInterval = 5) async -> Bool {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                continuation.resume(returning: semaphore.wait(timeout: .now() + timeoutSeconds) == .success)
            }
        }
    }

    @MainActor
    func testRefreshFastTelemetryCoalescesConcurrentCalls() async {
        final class CoalescingRegistry: @unchecked Sendable {
            static let shared = CoalescingRegistry()
            private let lock = NSLock()
            private var handlers: [String: @Sendable (URLRequest) -> (Int, Data)] = [:]
            func register(host: String, handler: @escaping @Sendable (URLRequest) -> (Int, Data)) {
                lock.lock(); handlers[host] = handler; lock.unlock()
            }
            func unregister(host: String) {
                lock.lock(); handlers.removeValue(forKey: host); lock.unlock()
            }
            func handler(for host: String) -> (@Sendable (URLRequest) -> (Int, Data))? {
                lock.lock(); defer { lock.unlock() }; return handlers[host]
            }
        }
        final class CoalescingURLProtocol: URLProtocol, @unchecked Sendable {
            override class func canInit(with request: URLRequest) -> Bool { true }
            override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
            override func startLoading() {
                let host = request.url?.host ?? ""
                guard let handler = CoalescingRegistry.shared.handler(for: host) else {
                    client?.urlProtocol(self, didFailWithError: URLError(.cannotFindHost))
                    return
                }
                let (code, data) = handler(request)
                let resp = HTTPURLResponse(url: request.url!, statusCode: code, httpVersion: nil, headerFields: nil)!
                client?.urlProtocol(self, didReceive: resp, cacheStoragePolicy: .notAllowed)
                client?.urlProtocol(self, didLoad: data)
                client?.urlProtocolDidFinishLoading(self)
            }
            override func stopLoading() {}
        }

        final class SharedState: @unchecked Sendable {
            let firstHealthEntered = DispatchSemaphore(value: 0)
            let releaseFirstHealth = DispatchSemaphore(value: 0)
            private let lock = NSLock()
            private var healthCalls = 0
            func nextHealthCall() -> Int {
                lock.lock(); defer { lock.unlock() }
                healthCalls += 1
                return healthCalls
            }
            var totalHealthCalls: Int {
                lock.lock(); defer { lock.unlock() }
                return healthCalls
            }
        }

        let host = "coalesce-\(UUID().uuidString.lowercased()).localhost"
        let shared = SharedState()
        defer { CoalescingRegistry.shared.unregister(host: host) }

        let healthPayload: @Sendable (String) -> Data = { version in
            Data("""
            {
              "status": "ok", "service": "gemini-web-api", "version": "\(version)",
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
            """.utf8)
        }

        CoalescingRegistry.shared.register(host: host) { req in
            switch req.url?.path {
            case "/health":
                let call = shared.nextHealthCall()
                if call == 1 {
                    shared.firstHealthEntered.signal()
                    _ = shared.releaseFirstHealth.wait(timeout: .now() + 5)
                    return (200, healthPayload("0.1.14"))
                }
                return (200, healthPayload("0.1.15"))
            case "/v1/gateway/queue":
                return (200, Data(#"{"concurrency":{"max":2,"active":0,"queued":0,"max_queue":null,"rejected":0},"running":[],"queued":[]}"#.utf8))
            case "/v1/gateway/config":
                return (200, Data(#"{"max_concurrency":2,"max_queue":null,"queue_timeout_seconds":0,"temporary_chat":false,"prompt_cache_ttl_seconds":3600,"process_session_models":[],"process_session_max_prompt_bytes":48000,"chat_only":false,"web_task_approvals_enabled":true,"mac_app_approvals_enabled":false}"#.utf8))
            case "/v1/gateway/stats":
                return (200, Data(#"{"uptime_seconds":10,"concurrency":{"max":2,"active":0,"queued":0,"max_queue":null,"rejected":0},"sticky":{"sessions":0,"chats":0,"hits":0,"misses":0,"hit_rate":0},"totals":{"requests_total":0,"requests_ok":0,"requests_failed":0,"avg_latency_ms":0,"input_tokens_est":0,"output_tokens_est":0,"cached_tokens_est":0,"sticky_hit_rate":0},"by_model":{},"process_session_cooldowns":{}}"#.utf8))
            case "/v1/gateway/requests":
                return (200, Data(#"{"count":0,"requests":[]}"#.utf8))
            default:
                return (404, Data())
            }
        }

        let cfg = URLSessionConfiguration.ephemeral
        cfg.protocolClasses = [CoalescingURLProtocol.self]
        let session = URLSession(configuration: cfg)
        let cfgURL = tempDir.appendingPathComponent("approver.json")
        let store = AppStore(
            approverStore: ApproverConfigStore(configURL: cfgURL),
            urlSession: session,
            userDefaults: defaults
        )
        store.gatewayBaseURL = "http://\(host):18090"

        let first = Task { await store.refreshFastTelemetry() }
        // Wait until first poll is actively suspended inside /health
        let entered = await Self.waitForSemaphore(shared.firstHealthEntered)
        XCTAssertTrue(entered)

        // Enqueue a second refresh while the first is in flight
        let second = Task { await store.refreshFastTelemetry() }
        await Task.yield()

        // Release the first poll; coalescing loop must run a second pass instead of dropping it
        shared.releaseFirstHealth.signal()
        await first.value
        await second.value

        XCTAssertEqual(shared.totalHealthCalls, 2)
        XCTAssertEqual(store.health?.version, "0.1.15")
    }

    @MainActor
    func testRefreshModulesAndPermissionsCoalescesConcurrentCalls() async throws {
        final class ModState: @unchecked Sendable {
            let firstEntered = DispatchSemaphore(value: 0)
            let releaseFirst = DispatchSemaphore(value: 0)
            private let lock = NSLock()
            private var printCalls = 0
            func nextPrintCall() -> Int {
                lock.lock(); defer { lock.unlock() }
                printCalls += 1
                return printCalls
            }
            var totalPrintCalls: Int {
                lock.lock(); defer { lock.unlock() }
                return printCalls
            }
        }

        let state = ModState()
        let binDir = tempDir.appendingPathComponent(".local/bin", isDirectory: true)
        let launchDir = tempDir.appendingPathComponent("Library/LaunchAgents", isDirectory: true)
        try FileManager.default.createDirectory(at: binDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: launchDir, withIntermediateDirectories: true)

        let mgr = ModuleManager(
            homeDirectory: tempDir,
            launchAgentsDirectory: launchDir,
            binDirectory: binDir,
            uid: 501
        ) { _, args in
            if args.first == "print", args.last?.hasSuffix("com.gemini-web-mcp.gateway") == true {
                let call = state.nextPrintCall()
                if call == 1 {
                    return await withCheckedContinuation { cont in
                        DispatchQueue.global(qos: .userInitiated).async {
                            state.firstEntered.signal()
                            _ = state.releaseFirst.wait(timeout: .now() + 5)
                            cont.resume(returning: CommandOutput(exitCode: 0, stdout: "state = running\npid = 1001\n", stderr: ""))
                        }
                    }
                }
                return CommandOutput(exitCode: 0, stdout: "state = running\npid = 2002\n", stderr: "")
            }
            return CommandOutput(exitCode: 1, stdout: "", stderr: "")
        }

        let cfgURL = tempDir.appendingPathComponent("approver.json")
        let store = AppStore(
            moduleManager: mgr,
            approverStore: ApproverConfigStore(configURL: cfgURL),
            userDefaults: defaults
        )

        let first = Task { await store.refreshModulesAndPermissions() }
        let entered = await Self.waitForSemaphore(state.firstEntered)
        XCTAssertTrue(entered)

        let second = Task { await store.refreshModulesAndPermissions() }
        await Task.yield()

        state.releaseFirst.signal()
        await first.value
        await second.value

        XCTAssertEqual(state.totalPrintCalls, 2)
        XCTAssertEqual(store.modules.first(where: { $0.kind == .api })?.pid, 2002)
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

        // First poll establishes HTTP 401 banner pointing to Settings & Updates
        await store.refreshFastTelemetry()
        XCTAssertTrue(store.lastError?.contains("401") == true)
        XCTAssertTrue(store.lastErrorRequiresSettings)
        XCTAssertFalse(store.lastError?.contains("Permissions & Auth") == true)

        // Second poll: pause after /health succeeds; 401 error must NOT have been cleared mid-poll
        AuthState.shared.pauseQueueOnce = true
        let secondPoll = Task { await store.refreshFastTelemetry() }
        let paused = await Self.waitForSemaphore(AuthState.shared.queuePaused)
        XCTAssertTrue(paused)
        XCTAssertTrue(store.lastError?.contains("401") == true, "401 banner must not flicker to nil after /health")

        AuthState.shared.releaseQueue.signal()
        await secondPoll.value
        XCTAssertTrue(store.lastError?.contains("401") == true)
        XCTAssertTrue(store.lastErrorRequiresSettings)

        // Once auth succeeds, telemetry error clears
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
                let body = #"{"ok": true, "data": {"ai_credits_remaining": 4200}, "error": null}"#
                let resp = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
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

        // Case 1: success response arrives after gateway goes offline -> ignored
        OfflineQuotaState.shared.shouldFail = false
        store.isGatewayOnline = true
        let successTask = Task { await store.refreshQuota() }
        let entered1 = await Self.waitForSemaphore(OfflineQuotaState.shared.requestEntered)
        XCTAssertTrue(entered1)
        store.isGatewayOnline = false
        OfflineQuotaState.shared.releaseRequest.signal()
        await successTask.value
        XCTAssertNil(store.quota)

        // Case 2: network failure arrives after gateway goes offline -> no stale error written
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
    func testForegroundAndViewingLogsStateTransitions() async {
        let cfgURL = tempDir.appendingPathComponent("approver.json")
        let store = AppStore(
            approverStore: ApproverConfigStore(configURL: cfgURL),
            userDefaults: defaults
        )
        XCTAssertTrue(store.isForegroundActive)
        XCTAssertFalse(store.isViewingLogs)

        store.setForegroundActive(false)
        XCTAssertFalse(store.isForegroundActive)

        store.setForegroundActive(true)
        XCTAssertTrue(store.isForegroundActive)

        store.setViewingLogs(true)
        XCTAssertTrue(store.isViewingLogs)
        store.setViewingLogs(false)
        XCTAssertFalse(store.isViewingLogs)
    }

    @MainActor
    func testInvalidGatewayURLErrorLocalizesAndFlagsSettingsRecovery() async {
        let cfgURL = tempDir.appendingPathComponent("approver.json")
        defaults.set(AppLanguageMode.zhHans.rawValue, forKey: "geminiStudioLanguage")
        let store = AppStore(
            approverStore: ApproverConfigStore(configURL: cfgURL),
            userDefaults: defaults
        )
        store.gatewayBaseURL = "not-a-valid-url"
        await store.refreshFastTelemetry()
        XCTAssertTrue(store.lastErrorRequiresSettings)
        XCTAssertTrue(store.lastError?.contains("网关地址无效") == true)

        store.clearError()
        XCTAssertNil(store.lastError)
        XCTAssertFalse(store.lastErrorRequiresSettings)

        defaults.set(AppLanguageMode.en.rawValue, forKey: "geminiStudioLanguage")
        await store.refreshHealthOnly()
        XCTAssertTrue(store.lastErrorRequiresSettings)
        XCTAssertTrue(store.lastError?.contains("Invalid gateway URL") == true)
    }

    @MainActor
    func testAppStoreTestGatewayConnectionAndLaunchAtLogin() async throws {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [AppStoreStubURLProtocol.self]
        let session = URLSession(configuration: config)

        AppStoreStubURLProtocol.handler = { request in
            let url = try XCTUnwrap(request.url)
            let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!
            switch url.path {
            case "/health":
                let json = """
                {
                  "status":"ok","service":"gemini-web-api","version":"0.1.22",
                  "client_initialized":true,"auth_status":"ready",
                  "web_task_approvals_enabled":true,"task_approval_watcher_running":true,"task_prefer_conversation_allow":true,
                  "mac_app_approvals_enabled":false,"chat_only":true,"automatic_transport_fallback":false,"temporary_chat":true,
                  "process_session_models":["auto","carbon","helium","neon"],"process_session_max_prompt_bytes":700000,"process_session_cooldowns":{},
                  "auth_required":false,"prompt_cache_ttl_seconds":3600,"sticky_sessions":1,"sticky_chats":1,"sticky_hits":0,"sticky_misses":1,
                  "concurrency":{"max":6,"active":0,"queued":0,"rejected":0}
                }
                """
                return (response, Data(json.utf8))
            case "/v1/models":
                let json = """
                {"data":[{"id":"gemini-4-neon"},{"id":"gemini-4-helium"},{"id":"gemini-4-carbon"},{"id":"gemini-4-argon"}]}
                """
                return (response, Data(json.utf8))
            default:
                return (response, Data("[]".utf8))
            }
        }
        defer { AppStoreStubURLProtocol.handler = nil }

        let mockLogin = AppStoreMockLaunchAtLoginController()
        let suiteName = "com.gemini-web-mcp.studio.tests"
        let defaults = UserDefaults(suiteName: suiteName)!
        defaults.removePersistentDomain(forName: suiteName)
        defer {
            defaults.removePersistentDomain(forName: suiteName)
            CFPreferencesAppSynchronize(suiteName as CFString)
            let plistURL = FileManager.default.homeDirectoryForCurrentUser
                .appendingPathComponent("Library/Preferences/\(suiteName).plist")
            try? FileManager.default.removeItem(at: plistURL)
        }

        let store = AppStore(
            launchAtLoginService: mockLogin,
            urlSession: session,
            userDefaults: defaults
        )

        XCTAssertFalse(store.launchAtLoginEnabled)
        store.setLaunchAtLogin(true, isChinese: false)
        XCTAssertTrue(store.launchAtLoginEnabled)
        XCTAssertEqual(mockLogin.registerCount, 1)

        await store.testGatewayConnection(isChinese: false)
        XCTAssertTrue(store.isGatewayOnline)
        XCTAssertEqual(store.health?.version, "0.1.22")
        XCTAssertNotNil(store.lastBanner)
        XCTAssertTrue(store.lastBanner?.contains("4 models ready (v0.1.22)") == true)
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
    func testInitAutoLoadsNonEmptyLANAPIKeyFromInjectedHome() async throws {
        let tempHome = FileManager.default.temporaryDirectory
            .appendingPathComponent("gemini-studio-appstore-lan-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempHome) }
        let launchAgentsDir = tempHome.appendingPathComponent("Library/LaunchAgents", isDirectory: true)
        let binDir = tempHome.appendingPathComponent("bin", isDirectory: true)
        try FileManager.default.createDirectory(at: launchAgentsDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: binDir, withIntermediateDirectories: true)

        let mgr = ModuleManager(
            homeDirectory: tempHome,
            launchAgentsDirectory: launchAgentsDir,
            binDirectory: binDir,
            uid: 501,
            retryBackoffMilliseconds: 1
        ) { _, _ in
            CommandOutput(exitCode: 0, stdout: "", stderr: "")
        }
        let apiPlist = try XCTUnwrap(mgr.plistURL(for: .api))
        try mgr.writeLaunchAgentPlist(for: .api, to: apiPlist)
        let lanService = LANSharingService(homeDirectory: tempHome, plistURL: apiPlist)
        _ = try await lanService.setLANSharing(
            enabled: true,
            customAPIKey: "lan-secret-key-123",
            requireAPIKey: true,
            restartAgent: false
        )

        let suiteName = "gemini-studio-test-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let store = AppStore(moduleManager: mgr, userDefaults: defaults)
        XCTAssertEqual(store.apiKey, "lan-secret-key-123")
    }
}

private final class AppStoreMockLaunchAtLoginController: LaunchAtLoginControlling, @unchecked Sendable {
    var enabled = false
    var registerCount = 0
    var unregisterCount = 0
    var errorToThrow: Error?

    func isEnabled() -> Bool {
        enabled
    }

    func setEnabled(_ enabled: Bool) throws {
        if let errorToThrow {
            throw errorToThrow
        }
        if enabled {
            registerCount += 1
        } else {
            unregisterCount += 1
        }
        self.enabled = enabled
    }
}

private final class AppStoreStubURLProtocol: URLProtocol, @unchecked Sendable {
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
