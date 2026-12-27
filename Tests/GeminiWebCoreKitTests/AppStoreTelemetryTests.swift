import Foundation
import XCTest
@testable import GeminiWebCoreKit

final class AppStoreTelemetryTests: XCTestCase {
    private static let testSuiteName = "com.gemini-web-mcp.studio.tests"
    private var defaults: UserDefaults!
    private var tempDir: URL!

    override func setUpWithError() throws {
        defaults = UserDefaults(suiteName: Self.testSuiteName)!
        defaults.removePersistentDomain(forName: Self.testSuiteName)
        tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("appstore-telemetry-tests-\(UUID().uuidString)", isDirectory: true)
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

    private static func waitForSemaphore(_ semaphore: DispatchSemaphore, timeoutSeconds: TimeInterval = 5) async -> Bool {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                continuation.resume(returning: semaphore.wait(timeout: .now() + timeoutSeconds) == .success)
            }
        }
    }

    @MainActor
    func testRefreshQuotaSurfacesHTTP503ErrorOnQuotaSummary() async {
        final class Quota503URLProtocol: URLProtocol, @unchecked Sendable {
            override class func canInit(with request: URLRequest) -> Bool { true }
            override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
            override func startLoading() {
                let body = #"{"ok": false, "data": null, "error": "Quota backend unavailable"}"#, resp = HTTPURLResponse(url: request.url!, statusCode: 503, httpVersion: nil, headerFields: nil)!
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
        let entered = await Self.waitForSemaphore(shared.firstHealthEntered)
        XCTAssertTrue(entered)

        let second = Task { await store.refreshFastTelemetry() }
        await Task.yield()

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

}
