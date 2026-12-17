import Foundation
import XCTest
@testable import GeminiWebCoreKit

final class AppStoreTests: XCTestCase {
    private var suiteName: String!
    private var defaults: UserDefaults!
    private var tempDir: URL!

    override func setUpWithError() throws {
        suiteName = "gemini-web-studio-tests-\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)!
        tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("appstore-tests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        if let suiteName {
            defaults?.removePersistentDomain(forName: suiteName)
        }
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
}
