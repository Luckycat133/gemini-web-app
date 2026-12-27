import Foundation
import XCTest
@testable import GeminiWebCoreKit

@MainActor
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
