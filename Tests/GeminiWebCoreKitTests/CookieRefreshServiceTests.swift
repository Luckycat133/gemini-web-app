import Foundation
import XCTest
@testable import GeminiWebCoreKit

final class CookieRefreshServiceTests: XCTestCase {
    private var tempDir: URL!

    override func setUpWithError() throws {
        tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("cookie-refresh-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        if let tempDir {
            try? FileManager.default.removeItem(at: tempDir)
        }
    }

    func testRunOnceWhenCLIMissingWritesFailureReceipt() {
        let cli = tempDir.appendingPathComponent("missing-cli")
        let statusURL = tempDir.appendingPathComponent("status.json")
        let cacheURL = tempDir.appendingPathComponent("cache.json")

        let svc = CookieRefreshService(cliURL: cli, statusFileURL: statusURL, cookieCacheURL: cacheURL)
        let status = svc.runOnceSync(mode: "once")
        XCTAssertFalse(status.ok)
        XCTAssertEqual(status.verified, false)
        XCTAssertTrue(status.error?.contains("not found") == true)

        let persisted = svc.readLastStatus()
        XCTAssertEqual(persisted?.ok, false)
        XCTAssertEqual(persisted?.mode, "once")
    }

    func testRunOnceSuccessUpdatesCacheAndWritesVerifiedReceipt() throws {
        let cli = tempDir.appendingPathComponent("fake-cli")
        let statusURL = tempDir.appendingPathComponent("state/status.json")
        let cacheURL = tempDir.appendingPathComponent("cookies/.cli_browser_session.json")
        try FileManager.default.createDirectory(at: cacheURL.deletingLastPathComponent(), withIntermediateDirectories: true)

        let script = """
        #!/bin/sh
        if [ "$1" != "refresh-cookies" ]; then
          echo "unexpected arg: $1" >&2
          exit 2
        fi
        echo '{}' > "\(cacheURL.path)"
        exit 0
        """
        try Data(script.utf8).write(to: cli)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: cli.path)

        let svc = CookieRefreshService(cliURL: cli, statusFileURL: statusURL, cookieCacheURL: cacheURL)
        let status = svc.runOnceSync(mode: "manual")
        XCTAssertTrue(status.ok)
        XCTAssertEqual(status.verified, true)
        XCTAssertNil(status.error)
        XCTAssertEqual(svc.readLastStatus()?.verified, true)
        XCTAssertTrue(svc.cookieCacheInfo().fresh)
    }
}
