import Foundation
import Testing
@testable import GeminiWebCoreKit

struct CookieRefreshServiceTests {
    @Test
    func missingCLISuccessMtimeCheckAndChromeWakeRetry() throws {
        let dir = try TestHelpers.makeTempDir("cookie-refresh")
        defer { try? FileManager.default.removeItem(at: dir) }
        let statusURL = dir.appendingPathComponent("state/status.json")
        let cacheURL = dir.appendingPathComponent("cookies/.cli_browser_session.json")
        try FileManager.default.createDirectory(at: cacheURL.deletingLastPathComponent(), withIntermediateDirectories: true)

        // Missing CLI
        let missingSvc = CookieRefreshService(cliURL: dir.appendingPathComponent("missing"), statusFileURL: statusURL, cookieCacheURL: cacheURL)
        let miss = missingSvc.runOnceSync(mode: "once")
        #expect(!miss.ok && miss.verified == false && miss.error?.contains("not found") == true && missingSvc.readLastStatus()?.mode == "once")

        // Success touches cache -> verified=true
        let cli = try TestHelpers.makeExecutable(at: dir.appendingPathComponent("cli"), body: "#!/bin/sh\n[ \"$1\" = \"refresh-cookies\" ] || exit 2\necho '{}' > \"\(cacheURL.path)\"\n")
        let svc = CookieRefreshService(cliURL: cli, statusFileURL: statusURL, cookieCacheURL: cacheURL)
        let ok = svc.runOnceSync(mode: "manual")
        #expect(ok.ok && ok.verified == true && ok.error == nil && svc.cookieCacheInfo().fresh)

        // No-op CLI with stale cache -> verified=false; reported data.cache_path -> verified=true
        let cookieDir = dir.appendingPathComponent("custom-cookies")
        let customCache = cookieDir.appendingPathComponent(".cli_browser_session.json")
        try FileManager.default.createDirectory(at: cookieDir, withIntermediateDirectories: true)
        try Data("{}".utf8).write(to: customCache)
        try FileManager.default.setAttributes([.modificationDate: Date().addingTimeInterval(-60)], ofItemAtPath: customCache.path)
        try TestHelpers.makeExecutable(at: cli, body: "#!/bin/sh\nexit 0\n")
        let envSvc = CookieRefreshService(cliURL: cli, statusFileURL: statusURL, environment: ["GEMINI_COOKIE_PATH": cookieDir.path])
        #expect(envSvc.cookieCacheURL.standardizedFileURL == customCache.standardizedFileURL)
        #expect(envSvc.runOnceSync(mode: "once").verified == false)

        let reported = dir.appendingPathComponent("alt/.cli_browser_session.json")
        try FileManager.default.createDirectory(at: reported.deletingLastPathComponent(), withIntermediateDirectories: true)
        try TestHelpers.makeExecutable(at: cli, body: "#!/bin/sh\necho '{}' > \"\(reported.path)\"\necho '{\"ok\":true,\"data\":{\"cache_path\":\"\(reported.path)\"}}'\n")
        #expect(envSvc.runOnceSync(mode: "once").verified == true)

        // Chrome wake retry on BROWSER_COOKIE_AUTH_REJECTED
        let marker = dir.appendingPathComponent("woke.flag")
        try TestHelpers.makeExecutable(at: cli, body: "#!/bin/sh\nif [ -f \"\(marker.path)\" ]; then echo '{}' > \"\(cacheURL.path)\"; echo '{\"ok\":true,\"data\":{\"cache_path\":\"\(cacheURL.path)\"}}'; exit 0; fi\necho '{\"ok\":false,\"error\":{\"message\":\"Auth required\",\"auth_reason\":\"BROWSER_COOKIE_AUTH_REJECTED\"}}'\nexit 1\n")
        let wakeSvc = CookieRefreshService(cliURL: cli, statusFileURL: statusURL, cookieCacheURL: cacheURL, timeoutSeconds: 10) {
            try? Data("1".utf8).write(to: marker); return true
        }
        let woken = wakeSvc.runOnceSync(mode: "once")
        #expect(woken.ok && woken.verified == true && woken.error == nil)
    }

    @Test
    func structuredErrorSecretRedactionTimeoutAndGrandchildPipe() throws {
        let dir = try TestHelpers.makeTempDir("cookie-sec")
        defer { try? FileManager.default.removeItem(at: dir) }
        let cli = dir.appendingPathComponent("cli"), statusURL = dir.appendingPathComponent("status.json"), cacheURL = dir.appendingPathComponent("cache.json")

        try TestHelpers.makeExecutable(at: cli, body: "#!/bin/sh\necho '{\"ok\":false,\"error\":{\"message\":\"Chrome profile locked\",\"auth_reason\":\"profile_locked\"}}'\nexit 1\n")
        let svc = CookieRefreshService(cliURL: cli, statusFileURL: statusURL, cookieCacheURL: cacheURL)
        #expect(svc.runOnceSync(mode: "interactive").error == "Chrome profile locked (profile_locked)")

        let secrets = [
            "__Secure-1PSID=secret_val", "__Secure-3PSID=abc", "Set-Cookie: foo=bar", "SAPISID=xyz", "SNlM0e=tok",
            "cookie=session_val", "authorization Bearer tok_123", "x-goog-api-key: AIzaSecretKey",
            "%5F%5FSecure-1PSID%3Dsecret_encoded", "__Secure-1PSIDTS=ts_val", "__Secure-1PSIDCC=cc_val",
            "SID=s_val", "HSID=h_val", "SSID=ss_val", "APISID=a_val",
            String(repeating: "a", count: 210) + " __Secure-1PSID=late_secret",
            "token_blob=ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789",
        ]
        for token in secrets {
            #expect(CookieRefreshService.sanitizeErrorSnippet("failed: \(token)").contains("redacted"), "Expected redaction for \(token)")
        }
        let logLine = CookieRefreshService.formatHeadlessLogLine(for: CookieRefreshStatus(checkedAt: "2026-12-20T00:00:00Z", mode: "once", ok: false, pid: 1234, verified: false, error: "__Secure-1PSID=supersecret1234567890"))
        #expect(!logLine.contains("supersecret1234567890") && logLine.contains("redacted"))

        // Timeout escalation on SIGTERM-ignoring child
        try TestHelpers.makeExecutable(at: cli, body: "#!/bin/sh\nexec /usr/bin/python3 -c 'import signal, time; signal.signal(signal.SIGTERM, signal.SIG_IGN); time.sleep(10)'\n")
        let timeoutRes = CookieRefreshService(cliURL: cli, statusFileURL: statusURL, cookieCacheURL: cacheURL, timeoutSeconds: 0.2, killGraceSeconds: 0.2).runOnceSync(mode: "once")
        #expect(!timeoutRes.ok && timeoutRes.error?.contains("timed out") == true)

        // Grandchild inheriting pipes does not deadlock
        try TestHelpers.makeExecutable(at: cli, body: "#!/bin/sh\necho '{}' > \"\(cacheURL.path)\"\n/bin/sleep 5 &\nexit 0\n")
        let start = Date()
        let gcRes = CookieRefreshService(cliURL: cli, statusFileURL: statusURL, cookieCacheURL: cacheURL, timeoutSeconds: 10).runOnceSync(mode: "once")
        #expect(gcRes.ok && gcRes.verified == true && Date().timeIntervalSince(start) < 3.0)
    }
}
