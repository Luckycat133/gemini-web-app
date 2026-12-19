import XCTest
@testable import GeminiWebCoreKit

private final class MockLaunchAtLoginController: LaunchAtLoginControlling, @unchecked Sendable {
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

final class Round1PolishTests: XCTestCase {
    func testLaunchAtLoginServiceGuardsNonAppBundle() throws {
        let service = LaunchAtLoginService(
            isAppBundleProvider: { false },
            statusProvider: { .enabled },
            registerAction: { XCTFail("Should not register outside .app bundle") },
            unregisterAction: { XCTFail("Should not unregister outside .app bundle") }
        )
        XCTAssertFalse(service.isEnabled())
        try service.setEnabled(true)
        XCTAssertFalse(service.isEnabled())
    }

    func testGatewayClientFetchModels() async throws {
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

    func testGatewayClientQuotaUses25SecondTimeoutAndStructuredErrorDetails() async throws {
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
            let body = #"{"error":{"message":"Chat retries paused","retry_cooldown_seconds":120,"hint":"Switch model or wait"}}"#
            return (response, Data(body.utf8))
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

    @MainActor
    func testAppStoreTestGatewayConnectionAndLaunchAtLogin() async throws {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [StubURLProtocol.self]
        let session = URLSession(configuration: config)

        StubURLProtocol.handler = { request in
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
        defer { StubURLProtocol.handler = nil }

        let mockLogin = MockLaunchAtLoginController()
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
}
