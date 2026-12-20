import XCTest
@testable import GeminiWebCoreKit

final class Round1SecurityHardeningTests: XCTestCase {
    private var tempDir: URL!

    override func setUpWithError() throws {
        tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("gwa-round1-tests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: tempDir)
    }

    func testApproverConfigStoreSetsRestrictivePermissionsAndRejectsSymlink() throws {
        let configURL = tempDir.appendingPathComponent("nested/config.json")
        let store = ApproverConfigStore(configURL: configURL)
        try store.save(ApproverConfig())

        let dirAttrs = try FileManager.default.attributesOfItem(atPath: configURL.deletingLastPathComponent().path)
        let dirMode = (dirAttrs[.posixPermissions] as? NSNumber)?.intValue
        XCTAssertEqual(dirMode, 0o700)

        let fileAttrs = try FileManager.default.attributesOfItem(atPath: configURL.path)
        let fileMode = (fileAttrs[.posixPermissions] as? NSNumber)?.intValue
        XCTAssertEqual(fileMode, 0o600)

        let targetURL = tempDir.appendingPathComponent("outside.json")
        try "{}".write(to: targetURL, atomically: true, encoding: .utf8)
        let linkURL = tempDir.appendingPathComponent("symlink-config.json")
        try FileManager.default.createSymbolicLink(at: linkURL, withDestinationURL: targetURL)

        let linkStore = ApproverConfigStore(configURL: linkURL)
        XCTAssertThrowsError(try linkStore.save(ApproverConfig())) { error in
            guard case ApproverConfigStoreError.symlinkRefused = error else {
                XCTFail("Expected symlinkRefused, got \(error)")
                return
            }
        }
    }

    func testCookieRefreshServiceRedactsSecretsInErrorSnippet() {
        let status = CookieRefreshStatus(
            checkedAt: "2026-12-20T00:00:00Z",
            mode: "once",
            ok: false,
            pid: 1234,
            verified: false,
            error: "__Secure-1PSID=supersecretvalue1234567890"
        )
        let line = CookieRefreshService.formatHeadlessLogLine(for: status)
        XCTAssertFalse(line.contains("supersecretvalue1234567890"))
        XCTAssertTrue(line.contains("redacted"))
    }

    func testGatewayClientURLValidationAndResponseCap() async throws {
        XCTAssertTrue(GatewayClient.isAllowedGatewayURL(URL(string: "http://127.0.0.1:18090")!))
        XCTAssertTrue(GatewayClient.isAllowedGatewayURL(URL(string: "https://example.com")!))
        XCTAssertFalse(GatewayClient.isAllowedGatewayURL(URL(string: "http://10.0.0.5:18090")!))
        XCTAssertFalse(GatewayClient.isAllowedGatewayURL(URL(string: "http://evil.local:18090")!))
        XCTAssertFalse(GatewayClient.isAllowedGatewayURL(URL(string: "file:///etc/passwd")!))

        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [StubURLProtocol.self]
        StubURLProtocol.handler = { request in
            let resp = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
            return (Data(repeating: 0x41, count: 2048), resp)
        }
        let session = URLSession(configuration: config)
        let client = GatewayClient(
            baseURL: URL(string: "http://127.0.0.1:18090")!,
            session: session,
            maxResponseBytes: 1024
        )

        do {
            _ = try await client.fetchHealth()
            XCTFail("Expected responseTooLarge error")
        } catch let error as GatewayClientError {
            guard case .responseTooLarge(1024) = error else {
                XCTFail("Unexpected error: \(error)")
                return
            }
        }
    }

    func testUpdatePackageVerifierPathTraversalAndSHA256() {
        XCTAssertTrue(UpdatePackageVerifier.isSafeArchiveEntryPath("Gemini Web Studio.app/Contents/Info.plist"))
        XCTAssertFalse(UpdatePackageVerifier.isSafeArchiveEntryPath("../outside.app"))
        XCTAssertFalse(UpdatePackageVerifier.isSafeArchiveEntryPath("/etc/passwd"))
        XCTAssertFalse(UpdatePackageVerifier.isSafeArchiveEntryPath("foo\\bar"))

        let payload = Data("hello-update".utf8)
        let hex = UpdatePackageVerifier.sha256Hex(of: payload)
        XCTAssertTrue(UpdatePackageVerifier.verifySHA256(data: payload, expectedHex: hex.uppercased()))
        XCTAssertFalse(UpdatePackageVerifier.verifySHA256(data: payload, expectedHex: String(repeating: "0", count: 64)))
        XCTAssertFalse(UpdatePackageVerifier.verifySHA256(data: payload, expectedHex: "short"))

        let safeDir = tempDir.appendingPathComponent("safe-extract")
        try? FileManager.default.createDirectory(at: safeDir, withIntermediateDirectories: true)
        try? "ok".write(to: safeDir.appendingPathComponent("file.txt"), atomically: true, encoding: .utf8)
        XCTAssertTrue(UpdatePackageVerifier.verifyExtractedDirectoryContainment(rootDirectory: safeDir))

        let escapeLink = safeDir.appendingPathComponent("escape")
        try? FileManager.default.createSymbolicLink(at: escapeLink, withDestinationURL: URL(fileURLWithPath: "/etc/passwd"))
        XCTAssertFalse(UpdatePackageVerifier.verifyExtractedDirectoryContainment(rootDirectory: safeDir))
        try? FileManager.default.removeItem(at: escapeLink)

        let danglingLink = safeDir.appendingPathComponent("dangling-escape")
        try? FileManager.default.createSymbolicLink(atPath: danglingLink.path, withDestinationPath: "../../nonexistent-escape-target")
        XCTAssertFalse(UpdatePackageVerifier.verifyExtractedDirectoryContainment(rootDirectory: safeDir))

        XCTAssertTrue(UpdateService.isAllowedUpdateAssetURL(URL(string: "https://github.com/example/app.zip")!))
        XCTAssertTrue(UpdateService.isAllowedUpdateAssetURL(URL(string: "http://127.0.0.1:8080/app.zip")!))
        XCTAssertFalse(UpdateService.isAllowedUpdateAssetURL(URL(string: "http://example.com/app.zip")!))
    }

    func testLogTailerBoundsOversizedLine() throws {
        let logURL = tempDir.appendingPathComponent("huge.log")
        let oversized = String(repeating: "X", count: 10_000)
        try oversized.write(to: logURL, atomically: true, encoding: .utf8)

        let tailer = LogTailer(gatewayLogURL: logURL, approverLogURL: logURL, maxTailBytes: 65_536, maxLineBytes: 1024)
        let entries = tailer.tail(source: .gateway, maxLines: 10)
        XCTAssertEqual(entries.count, 1)
        XCTAssertLessThan(entries[0].rawLine.utf8.count, 1200)
    }

    func testSecureFileIORejectsAncestorSymlinkAndOversizedRead() throws {
        let realTargetDir = tempDir.appendingPathComponent("real-dir")
        try FileManager.default.createDirectory(at: realTargetDir, withIntermediateDirectories: true)
        let symlinkParent = tempDir.appendingPathComponent("link-parent")
        try FileManager.default.createSymbolicLink(at: symlinkParent, withDestinationURL: realTargetDir)
        let targetFile = symlinkParent.appendingPathComponent("secret.json")

        XCTAssertThrowsError(try SecureFileIO.writeAtomicPrivateFile(Data("{}".utf8), to: targetFile)) { error in
            guard case SecureFileIOError.symlinkRefused = error else {
                XCTFail("Expected symlinkRefused for ancestor symlink, got \(error)")
                return
            }
        }

        let largeFile = tempDir.appendingPathComponent("large.bin")
        try Data(repeating: 0x42, count: 2048).write(to: largeFile)
        XCTAssertThrowsError(try SecureFileIO.readRegularFileNoFollow(largeFile, maxBytes: 1024)) { error in
            guard case SecureFileIOError.fileTooLarge = error else {
                XCTFail("Expected fileTooLarge, got \(error)")
                return
            }
        }

        let symlinkFile = tempDir.appendingPathComponent("link-file.json")
        try FileManager.default.createSymbolicLink(at: symlinkFile, withDestinationURL: largeFile)
        XCTAssertThrowsError(try SecureFileIO.readRegularFileNoFollow(symlinkFile)) { error in
            guard case SecureFileIOError.symlinkRefused = error else {
                XCTFail("Expected symlinkRefused for symlinked file read, got \(error)")
                return
            }
        }
        XCTAssertThrowsError(try SecureFileIO.writeAtomicPrivateFile(Data("{}".utf8), to: symlinkFile)) { error in
            guard case SecureFileIOError.symlinkRefused = error else {
                XCTFail("Expected symlinkRefused for symlinked file write, got \(error)")
                return
            }
        }
    }
}

private final class StubURLProtocol: URLProtocol, @unchecked Sendable {
    nonisolated(unsafe) static var handler: (@Sendable (URLRequest) throws -> (Data, HTTPURLResponse))?

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        guard let handler = Self.handler else {
            client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
            return
        }
        do {
            let (data, response) = try handler(request)
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        } catch {
            client?.urlProtocol(self, didFailWithError: error)
        }
    }
    override func stopLoading() {}
}
