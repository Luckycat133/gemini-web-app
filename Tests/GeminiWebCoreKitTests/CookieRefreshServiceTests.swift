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

    func testRunOnceParsesStructuredStdoutFailureAndRedactsSecrets() throws {
        let cli = tempDir.appendingPathComponent("fail-cli")
        let statusURL = tempDir.appendingPathComponent("state/status.json")
        let cacheURL = tempDir.appendingPathComponent("cookies/.cli_browser_session.json")

        let script = """
        #!/bin/sh
        echo '{"ok":false,"error":{"message":"Chrome profile locked","auth_reason":"profile_locked"}}'
        exit 1
        """
        try Data(script.utf8).write(to: cli)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: cli.path)

        let svc = CookieRefreshService(cliURL: cli, statusFileURL: statusURL, cookieCacheURL: cacheURL)
        let status = svc.runOnceSync(mode: "interactive")
        XCTAssertFalse(status.ok)
        XCTAssertEqual(status.verified, false)
        XCTAssertEqual(status.error, "Chrome profile locked (profile_locked)")

        let secretScript = """
        #!/bin/sh
        echo '{"ok":false,"error":{"message":"bad __Secure-1PSID=secret_val","auth_reason":"cookie_invalid"}}'
        exit 1
        """
        try Data(secretScript.utf8).write(to: cli)
        let redacted = svc.runOnceSync(mode: "interactive")
        XCTAssertFalse(redacted.ok)
        XCTAssertTrue(redacted.error?.contains("redacted") == true)

        for token in [
            "__Secure-3PSID=abc",
            "Set-Cookie: foo=bar",
            "SAPISID=xyz",
            "SNlM0e=tok",
            "cookie=session_val",
            "authorization Bearer tok_123",
            "x-goog-api-key: AIzaSecretKey",
            "%5F%5FSecure-1PSID%3Dsecret_encoded",
            "__Secure-1PSIDTS=ts_val",
            "__Secure-1PSIDCC=cc_val",
            "SID=s_val",
            "HSID=h_val",
            "SSID=ss_val",
            "APISID=a_val",
            String(repeating: "a", count: 210) + " __Secure-1PSID=late_secret",
            "token_blob=ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789",
        ] {
            let s = """
            #!/bin/sh
            echo 'failed: \(token)' >&2
            exit 1
            """
            try Data(s.utf8).write(to: cli)
            let res = svc.runOnceSync(mode: "interactive")
            XCTAssertFalse(res.ok)
            XCTAssertTrue(res.error?.contains("redacted") == true, "Expected redaction for \(token)")
        }
    }

    func testRunOnceChecksCacheMtimeAdvancementAndRespectsGeminiCookiePath() throws {
        let cli = tempDir.appendingPathComponent("noop-cli")
        let statusURL = tempDir.appendingPathComponent("state/status.json")
        let cookieDir = tempDir.appendingPathComponent("custom-cookies")
        try FileManager.default.createDirectory(at: cookieDir, withIntermediateDirectories: true)
        let cacheURL = cookieDir.appendingPathComponent(".cli_browser_session.json")
        try Data("{}".utf8).write(to: cacheURL)
        let oldDate = Date().addingTimeInterval(-60)
        try FileManager.default.setAttributes([.modificationDate: oldDate], ofItemAtPath: cacheURL.path)

        // Exits 0 without touching cache -> verified must be false even though cache is <50m old
        let noopScript = """
        #!/bin/sh
        exit 0
        """
        try Data(noopScript.utf8).write(to: cli)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: cli.path)

        let svc = CookieRefreshService(
            cliURL: cli,
            statusFileURL: statusURL,
            environment: ["GEMINI_COOKIE_PATH": cookieDir.path]
        )
        XCTAssertEqual(svc.cookieCacheURL.standardizedFileURL, cacheURL.standardizedFileURL)
        let staleRun = svc.runOnceSync(mode: "once")
        XCTAssertTrue(staleRun.ok)
        XCTAssertEqual(staleRun.verified, false)

        // Now write a fresh cache at a path reported via stdout data.cache_path
        let reportedCache = tempDir.appendingPathComponent("alt/.cli_browser_session.json")
        try FileManager.default.createDirectory(at: reportedCache.deletingLastPathComponent(), withIntermediateDirectories: true)
        let reportedScript = """
        #!/bin/sh
        echo '{}' > "\(reportedCache.path)"
        echo '{"ok":true,"data":{"cache_path":"\(reportedCache.path)"}}'
        exit 0
        """
        try Data(reportedScript.utf8).write(to: cli)
        let freshRun = svc.runOnceSync(mode: "once")
        XCTAssertTrue(freshRun.ok)
        XCTAssertEqual(freshRun.verified, true)
    }

    func testRunOnceTimeoutReportsClearMessage() throws {
        let cli = tempDir.appendingPathComponent("hang-cli")
        let statusURL = tempDir.appendingPathComponent("state/status.json")
        let cacheURL = tempDir.appendingPathComponent("cookies/.cli_browser_session.json")

        let script = """
        #!/bin/sh
        exec /usr/bin/python3 -c 'import signal, time; signal.signal(signal.SIGTERM, signal.SIG_IGN); time.sleep(10)'
        """
        try Data(script.utf8).write(to: cli)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: cli.path)

        let svc = CookieRefreshService(
            cliURL: cli,
            statusFileURL: statusURL,
            cookieCacheURL: cacheURL,
            timeoutSeconds: 0.2,
            killGraceSeconds: 0.2
        )
        let status = svc.runOnceSync(mode: "once")
        XCTAssertFalse(status.ok)
        XCTAssertEqual(status.verified, false)
        XCTAssertTrue(status.error?.contains("timed out") == true)
    }

    func testRunOnceDoesNotDeadlockWhenGrandchildInheritsPipeFDs() throws {
        let cli = tempDir.appendingPathComponent("grandchild-cli")
        let statusURL = tempDir.appendingPathComponent("state/status.json")
        let cacheURL = tempDir.appendingPathComponent("cookies/.cli_browser_session.json")
        try FileManager.default.createDirectory(at: cacheURL.deletingLastPathComponent(), withIntermediateDirectories: true)

        let script = """
        #!/bin/sh
        echo '{}' > "\(cacheURL.path)"
        /bin/sleep 5 &
        exit 0
        """
        try Data(script.utf8).write(to: cli)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: cli.path)

        let svc = CookieRefreshService(
            cliURL: cli,
            statusFileURL: statusURL,
            cookieCacheURL: cacheURL,
            timeoutSeconds: 10
        )
        let start = Date()
        let status = svc.runOnceSync(mode: "once")
        let elapsed = Date().timeIntervalSince(start)
        XCTAssertTrue(status.ok)
        XCTAssertEqual(status.verified, true)
        XCTAssertLessThan(elapsed, 3.0)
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

    func testRunOnceRetriesAfterChromeWakeOnAuthRejected() throws {
        let cli = tempDir.appendingPathComponent("flaky-auth-cli")
        let marker = tempDir.appendingPathComponent("woke.flag")
        let statusURL = tempDir.appendingPathComponent("state/status.json")
        let cacheURL = tempDir.appendingPathComponent("cookies/.cli_browser_session.json")
        try FileManager.default.createDirectory(at: cacheURL.deletingLastPathComponent(), withIntermediateDirectories: true)

        let script = """
        #!/bin/sh
        if [ -f "\(marker.path)" ]; then
            echo '{"cookies":{}}' > "\(cacheURL.path)"
            echo '{"ok":true,"data":{"cache_path":"\(cacheURL.path)"}}'
            exit 0
        fi
        echo '{"ok":false,"error":{"message":"Gemini authentication is required.","auth_reason":"BROWSER_COOKIE_AUTH_REJECTED"}}'
        exit 1
        """
        try Data(script.utf8).write(to: cli)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: cli.path)

        let svc = CookieRefreshService(
            cliURL: cli,
            statusFileURL: statusURL,
            cookieCacheURL: cacheURL,
            timeoutSeconds: 10,
            chromeWakeHandler: {
                try? Data("1".utf8).write(to: marker)
                return true
            }
        )
        let status = svc.runOnceSync(mode: "once")
        XCTAssertTrue(status.ok)
        XCTAssertEqual(status.verified, true)
        XCTAssertNil(status.error)
    }
}
