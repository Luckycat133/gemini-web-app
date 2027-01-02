import Foundation
import Testing
@testable import GeminiWebCoreKit

private final class MockLaunchAtLoginController: LaunchAtLoginControlling, @unchecked Sendable {
    let state = LockedBox<(enabled: Bool, registers: Int)>((false, 0))
    func isEnabled() -> Bool { state.current.enabled }
    func setEnabled(_ enabled: Bool) throws {
        state.withLock { $0.enabled = enabled; if enabled { $0.registers += 1 } }
    }
}

@MainActor
struct AppStoreTests {
    private func makeStore(
        host: String? = nil, defaults: UserDefaults = InMemoryUserDefaults(),
        tempDir: URL, moduleManager: ModuleManager? = nil,
        launchAtLogin: any LaunchAtLoginControlling = MockLaunchAtLoginController(),
        logTailer: LogTailer = LogTailer(),
        handler: TestHTTPProtocol.Handler? = nil
    ) -> AppStore {
        let session = (host != nil && handler != nil) ? TestHTTPProtocol.makeSession(host: host!, handler: handler!) : URLSession.shared
        let store = AppStore(
            moduleManager: moduleManager ?? ModuleManager(homeDirectory: tempDir, launchAgentsDirectory: tempDir.appendingPathComponent("LaunchAgents"), binDirectory: tempDir.appendingPathComponent("bin")),
            approverStore: ApproverConfigStore(configURL: tempDir.appendingPathComponent("approver.json")),
            launchAtLoginService: launchAtLogin, logTailer: logTailer, urlSession: session, userDefaults: defaults
        )
        if let host { store.gatewayBaseURL = "http://\(host):18090" }
        return store
    }

    @Test
    func urlValidationPersistenceFirstRunNoticeAndStateTransitions() async throws {
        for valid in ["http://127.0.0.1:18090", "https://gateway.example.com/api", "  http://localhost:9000  "] {
            #expect(AppStore.isValidGatewayURL(valid))
        }
        for invalid in ["", "   ", "127.0.0.1:18090", "ftp://127.0.0.1:18090", "http://", "https:///path-only", "http://127.0.0.1:notaport"] {
            #expect(!AppStore.isValidGatewayURL(invalid))
        }

        let dir = try TestHelpers.makeTempDir("appstore-core")
        defer { try? FileManager.default.removeItem(at: dir) }
        let defaults = InMemoryUserDefaults()
        defaults.set("javascript:alert(1)", forKey: "gemini_web_studio.gateway_base_url")

        let store = makeStore(defaults: defaults, tempDir: dir)
        #expect(store.gatewayBaseURL == "http://127.0.0.1:18090")
        #expect(!store.firstRunNoticeDismissed)
        store.dismissFirstRunNotice()
        #expect(store.firstRunNoticeDismissed && defaults.bool(forKey: AppStore.firstRunNoticeDismissedKey))

        store.gatewayBaseURL = "http://127.0.0.1:19090"
        store.gatewayBaseURL = "ftp://invalid.example.com"
        store.gatewayBaseURL = "not-a-url"
        #expect(defaults.string(forKey: "gemini_web_studio.gateway_base_url") == "http://127.0.0.1:19090")
        #expect(makeStore(defaults: defaults, tempDir: dir).gatewayBaseURL == "http://127.0.0.1:19090")

        // URL change clears telemetry state
        store.isGatewayOnline = true
        store.quota = QuotaSummary(ok: true, tier: "Ultra", abuseStatus: nil, buckets: [], error: nil, aiCreditsRemaining: 500)
        store.gatewayBaseURL = "http://127.0.0.1:19999"
        #expect(!store.isGatewayOnline && store.health == nil && store.quota == nil && store.mcpMonitor == nil)

        // Foreground & viewing logs transitions + invalid URL localized errors
        store.setForegroundActive(false); #expect(!store.isForegroundActive)
        store.setForegroundActive(true); #expect(store.isForegroundActive)
        store.setViewingLogs(true); #expect(store.isViewingLogs)
        store.setViewingLogs(false); #expect(!store.isViewingLogs)

        defaults.set(AppLanguageMode.zhHans.rawValue, forKey: "geminiStudioLanguage")
        store.gatewayBaseURL = "not-a-valid-url"
        await store.refreshFastTelemetry()
        #expect(store.lastErrorRequiresSettings && store.lastError?.contains("网关地址无效") == true)
        store.clearError()
        #expect(store.lastError == nil && !store.lastErrorRequiresSettings)
        defaults.set(AppLanguageMode.en.rawValue, forKey: "geminiStudioLanguage")
        await store.refreshHealthOnly()
        #expect(store.lastErrorRequiresSettings && store.lastError?.contains("Invalid gateway URL") == true)
    }

    @Test
    func testConnectionLaunchAtLoginAndLANKeyAutoLoad() async throws {
        let dir = try TestHelpers.makeTempDir("appstore-conn")
        defer { try? FileManager.default.removeItem(at: dir) }
        let host = "store-conn-\(UUID().uuidString.lowercased()).localhost"
        defer { TestHTTPProtocol.unregister(host: host) }

        let mockLogin = MockLaunchAtLoginController()
        let store = makeStore(host: host, tempDir: dir, launchAtLogin: mockLogin) { req in
            switch req.url?.path {
            case "/health": TestHelpers.httpResponse(req, body: TestHelpers.healthJSON(version: "0.1.22"))
            case "/v1/models": TestHelpers.httpResponse(req, body: #"{"data":[{"id":"gemini-4-neon"},{"id":"gemini-4-helium"},{"id":"gemini-4-carbon"},{"id":"gemini-4-argon"}]}"#)
            default: TestHelpers.httpResponse(req, body: "[]")
            }
        }
        store.setLaunchAtLogin(true, isChinese: false)
        #expect(store.launchAtLoginEnabled && mockLogin.state.current.registers == 1)

        await store.testGatewayConnection(isChinese: false)
        #expect(store.isGatewayOnline && store.health?.version == "0.1.22")
        #expect(store.lastBanner?.contains("4 models ready (v0.1.22)") == true)

        // Init auto-loads LAN API key from gateway plist
        let mgr = ModuleManager(homeDirectory: dir, launchAgentsDirectory: dir.appendingPathComponent("Library/LaunchAgents"), binDirectory: dir.appendingPathComponent("bin"), uid: 501, retryBackoffMilliseconds: 1) { _, _ in CommandOutput(exitCode: 0, stdout: "", stderr: "") }
        let apiPlist = try #require(mgr.plistURL(for: .api))
        try mgr.writeLaunchAgentPlist(for: .api, to: apiPlist)
        _ = try await LANSharingService(homeDirectory: dir, plistURL: apiPlist).setLANSharing(enabled: true, customAPIKey: "lan-secret-key-123", requireAPIKey: true, restartAgent: false)
        #expect(AppStore(moduleManager: mgr, userDefaults: InMemoryUserDefaults()).apiKey == "lan-secret-key-123")
    }

    @Test
    func telemetry401NoFlickerQuota503OfflineGuardAndRequestsError() async throws {
        let dir = try TestHelpers.makeTempDir("appstore-401")
        defer { try? FileManager.default.removeItem(at: dir) }
        let host = "store-401-\(UUID().uuidString.lowercased()).localhost"
        defer { TestHTTPProtocol.unregister(host: host) }

        let qPaused = DispatchSemaphore(value: 0), qRelease = DispatchSemaphore(value: 0)
        let state = LockedBox<(auth401: Bool, pauseQueue: Bool, failReqs: Bool, quota503: Bool)>((true, false, false, false))
        let store = makeStore(host: host, tempDir: dir) { req in
            let path = req.url?.path ?? ""
            let snap = state.current
            if path == "/health" { return TestHelpers.httpResponse(req, body: TestHelpers.healthJSON(version: "0.1.14")) }
            if path == "/v1/quota" {
                if snap.quota503 { return TestHelpers.httpResponse(req, code: 503, body: #"{"ok":false,"data":null,"error":"Quota backend unavailable"}"#) }
                qPaused.signal()
                _ = qRelease.wait(timeout: .now() + 5)
                return TestHelpers.httpResponse(req, body: #"{"ok":true,"data":{"ai_credits_remaining":4200}}"#)
            }
            if path == "/v1/gateway/queue", state.withLock({ let v = $0.pauseQueue; $0.pauseQueue = false; return v }) {
                qPaused.signal()
                _ = qRelease.wait(timeout: .now() + 5)
            }
            if snap.auth401 { return TestHelpers.httpResponse(req, code: 401, body: #"{"error":{"message":"Unauthorized"}}"#) }
            if path == "/v1/gateway/requests", snap.failReqs { return TestHelpers.httpResponse(req, code: 500, body: #"{"error":{"message":"db locked"}}"#) }
            return switch path {
            case "/v1/gateway/queue": TestHelpers.httpResponse(req, body: TestHelpers.emptyQueueJSON)
            case "/v1/gateway/config": TestHelpers.httpResponse(req, body: TestHelpers.defaultConfigJSON)
            case "/v1/gateway/stats": TestHelpers.httpResponse(req, body: TestHelpers.emptyStatsJSON)
            default: TestHelpers.httpResponse(req, body: TestHelpers.emptyRequestsJSON)
            }
        }

        await store.refreshFastTelemetry()
        #expect(store.lastError?.contains("401") == true && store.lastErrorRequiresSettings)

        state.withLock { $0.pauseQueue = true }
        let poll2 = Task { await store.refreshFastTelemetry() }
        #expect(await TestHelpers.waitForSemaphore(qPaused))
        #expect(store.lastError?.contains("401") == true)
        qRelease.signal()
        await poll2.value

        state.withLock { $0.auth401 = false; $0.failReqs = true }
        await store.refreshFastTelemetry()
        #expect(store.lastError == nil && store.requestsError != nil)
        state.withLock { $0.failReqs = false }
        await store.refreshFastTelemetry()
        #expect(store.requestsError == nil)

        // Quota 503 surfaces error; going offline mid-flight discards stale quota response
        state.withLock { $0.quota503 = true }
        await store.refreshQuota()
        #expect(store.quota?.ok == false && store.quota?.error == "Quota backend unavailable")

        store.quota = nil
        state.withLock { $0.quota503 = false }
        let qTask = Task { await store.refreshQuota() }
        #expect(await TestHelpers.waitForSemaphore(qPaused))
        store.isGatewayOnline = false
        qRelease.signal()
        await qTask.value
        #expect(store.quota == nil)
    }

    @Test
    func pollEfficiencyHealthOnlyCoalescingAndActiveLogSource() async throws {
        let dir = try TestHelpers.makeTempDir("appstore-poll")
        defer { try? FileManager.default.removeItem(at: dir) }
        let host = "store-poll-\(UUID().uuidString.lowercased()).localhost"
        defer { TestHTTPProtocol.unregister(host: host) }

        let entered = DispatchSemaphore(value: 0), release = DispatchSemaphore(value: 0)
        let state = LockedBox<(counts: [String: Int], blockFirstHealth: Bool)>(([:], false))
        let store = makeStore(host: host, tempDir: dir) { req in
            let path = req.url?.path ?? ""
            let n = state.withLock { s -> Int in s.counts[path, default: 0] += 1; return s.counts[path]! }
            if path == "/health" {
                let shouldBlock = state.withLock { let v = $0.blockFirstHealth; $0.blockFirstHealth = false; return v }
                if shouldBlock { entered.signal(); _ = release.wait(timeout: .now() + 5) }
                return TestHelpers.httpResponse(req, body: TestHelpers.healthJSON(version: n > 1 ? "0.1.44" : "0.1.43"))
            }
            return switch path {
            case "/v1/gateway/queue": TestHelpers.httpResponse(req, body: TestHelpers.emptyQueueJSON)
            case "/v1/gateway/config": TestHelpers.httpResponse(req, body: TestHelpers.defaultConfigJSON)
            case "/v1/gateway/stats": TestHelpers.httpResponse(req, body: TestHelpers.emptyStatsJSON.replacingOccurrences(of: "\"avg_latency_ms\":0", with: "\"avg_latency_ms\":1000,\"avg_ttft_ms\":350"))
            default: TestHelpers.httpResponse(req, body: TestHelpers.emptyRequestsJSON)
            }
        }

        // Health-only hits /health exclusively
        await store.refreshHealthOnly()
        #expect(store.isGatewayOnline && store.queue == nil && state.current.counts == ["/health": 1])

        // First fast poll fetches config; second skips config; menu bar skips config & requests
        await store.refreshFastTelemetry()
        #expect(store.runtimeConfig != nil && state.current.counts["/v1/gateway/config"] == 1)
        await store.refreshFastTelemetry()
        #expect(state.current.counts["/v1/gateway/config"] == 1 && state.current.counts["/v1/gateway/stats"] == 2)
        await store.refreshRuntimeConfig()
        #expect(state.current.counts["/v1/gateway/config"] == 2)
        await store.refreshMenuBarTelemetry()
        #expect(state.current.counts["/v1/gateway/requests"] == 2 && store.stats?.totals.avgTtftMs == 350)

        // Coalescing concurrent fast polls runs exactly 2 cycles and lands on latest version
        let beforeHealth = state.current.counts["/health"] ?? 0
        state.withLock { $0.blockFirstHealth = true }
        let t1 = Task { await store.refreshFastTelemetry() }
        #expect(await TestHelpers.waitForSemaphore(entered))
        let t2 = Task { await store.refreshFastTelemetry() }
        await Task.yield()
        release.signal()
        await t1.value; await t2.value
        #expect((state.current.counts["/health"] ?? 0) == beforeHealth + 2 && store.health?.version == "0.1.44")

        // Coalescing concurrent module refreshes + active log source isolation
        let modEntered = DispatchSemaphore(value: 0), modRelease = DispatchSemaphore(value: 0)
        let modCalls = LockedBox(0)
        let mgr = ModuleManager(homeDirectory: dir, launchAgentsDirectory: dir.appendingPathComponent("Library/LaunchAgents"), binDirectory: dir.appendingPathComponent(".local/bin"), uid: 501) { _, args in
            guard args.first == "print", args.last?.hasSuffix("com.gemini-web-mcp.gateway") == true else { return CommandOutput(exitCode: 1, stdout: "", stderr: "") }
            let call = modCalls.withLock { $0 += 1; return $0 }
            if call == 1 {
                return await withCheckedContinuation { cont in
                    DispatchQueue.global(qos: .userInitiated).async {
                        modEntered.signal()
                        _ = modRelease.wait(timeout: .now() + 5)
                        cont.resume(returning: CommandOutput(exitCode: 0, stdout: "state = running\npid = 1001\n", stderr: ""))
                    }
                }
            }
            return CommandOutput(exitCode: 0, stdout: "state = running\npid = 2002\n", stderr: "")
        }
        let gwLog = dir.appendingPathComponent("gw.log"), apLog = dir.appendingPathComponent("ap.log")
        try "2027-01-01 21:00:00 INFO gateway: hi\n".write(to: gwLog, atomically: true, encoding: .utf8)
        try "[2027-01-01 21:00:01] [APPROVED] Allow once\n".write(to: apLog, atomically: true, encoding: .utf8)
        let tailer = LogTailer(gatewayLogURL: gwLog, approverLogURL: apLog)
        let store2 = makeStore(tempDir: dir, moduleManager: mgr, logTailer: tailer)

        let m1 = Task { await store2.refreshModulesAndPermissions() }
        #expect(await TestHelpers.waitForSemaphore(modEntered))
        let m2 = Task { await store2.refreshModulesAndPermissions() }
        await Task.yield()
        modRelease.signal()
        await m1.value; await m2.value
        #expect(modCalls.current == 2 && store2.modules.first(where: { $0.kind == .api })?.pid == 2002)

        store2.setActiveLogSource(.approver)
        store2.setViewingLogs(true)
        await store2.refreshLogs()
        #expect(tailer.diskReadCount(for: .approver) == 1 && tailer.diskReadCount(for: .gateway) == 0 && store2.approverLogs.count == 1)
    }
}
