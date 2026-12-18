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
            {"data":[{"id":"gemini-4-neon"},{"id":"gemini-4-hydrogen"}]}
            """
            return (response, Data(json.utf8))
        }
        defer { StubURLProtocol.handler = nil }

        let client = GatewayClient(baseURL: URL(string: "http://127.0.0.1:18090")!, session: session)
        let models = try await client.fetchModels()
        XCTAssertEqual(models, ["gemini-4-neon", "gemini-4-hydrogen"])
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
                  "process_session_models":["auto","carbon","hydrogen","neon"],"process_session_max_prompt_bytes":700000,"process_session_cooldowns":{},
                  "auth_required":false,"prompt_cache_ttl_seconds":3600,"sticky_sessions":1,"sticky_chats":1,"sticky_hits":0,"sticky_misses":1,
                  "concurrency":{"max":6,"active":0,"queued":0,"rejected":0}
                }
                """
                return (response, Data(json.utf8))
            case "/v1/models":
                let json = """
                {"data":[{"id":"gemini-4-neon"},{"id":"gemini-4-hydrogen"},{"id":"gemini-4-carbon"},{"id":"gemini-4-argon"}]}
                """
                return (response, Data(json.utf8))
            default:
                return (response, Data("[]".utf8))
            }
        }
        defer { StubURLProtocol.handler = nil }

        let mockLogin = MockLaunchAtLoginController()
        let suiteName = "Round1PolishTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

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
