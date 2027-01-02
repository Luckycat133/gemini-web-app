import Foundation
import Testing
@testable import GeminiWebCoreKit

struct LogTailerTests {
    @Test
    func parsesLoguruStdlibBracketAndPlainPatterns() {
        let tailer = LogTailer()
        let cases: [(line: String, source: LogSource, ts: String?, level: LogLevel, cat: String)] = [
            ("2026-12-15 23:22:47.391 | SUCCESS  | gemini_webapi.client:init:346 - Session ready", .gateway, "23:22:47", .success, "gemini_webapi.client:init:346"),
            ("[APPROVED] Always allow clicked on Gemini.app", .approver, nil, .success, "approver"),
            ("WARNING: Retrying confirmed chat request reason=timeout", .gateway, nil, .warning, "gateway"),
            ("Chat retries exhausted after 3 attempts", .gateway, nil, .error, "gateway"),
            ("ERROR: access denied reading session", .gateway, nil, .error, "gateway"),
            ("[UNVERIFIED] Clicked allow | card still visible | retry pending", .approver, nil, .warning, "approver"),
            ("component | not-a-level | payload with pipes", .gateway, nil, .info, "gateway"),
            ("[2026-12-17 14:23:05] WARNING: Accessibility permission missing", .approver, "14:23:05", .warning, "approver"),
            ("[2026-12-17 14:23:06] gemini-auto-approve v0.1.5 watching Gemini.app", .approver, "14:23:06", .success, "lifecycle"),
            ("[2026-12-17 14:23:07] [APPROVED] Always allow clicked", .approver, "14:23:07", .success, "approver"),
            ("[2026-12-17 14:23:08] [UNVERIFIED] Button still visible", .approver, "14:23:08", .warning, "approver"),
            ("[2026-12-17 14:23:09] ERROR: AXUIElement copy failed", .approver, "14:23:09", .error, "approver"),
            ("[2026-12-17 14:23:10] Idle scan complete", .approver, "14:23:10", .info, "approver"),
            ("[2026-12-19 06:10:00] gateway_request_error model=gemini-2.5-pro status=502", .gateway, "06:10:00", .error, "gateway"),
            ("[2026-12-19 06:11:00] Retrying canned refusal attempt=1/2", .gateway, "06:11:00", .warning, "canned_refusal"),
            ("[2026-12-19 13:02:11] Retrying tool-amnesia refusal model=helium attempt=1/2", .gateway, "13:02:11", .warning, "tool_amnesia"),
            ("[2026-12-19 12:41:02] Skipping scan reason=tree_truncated", .approver, "12:41:02", .warning, "approver"),
            ("[2026-12-19 13:10:00] Retrying confirmed Chat generation failure reason=failed: timeout", .gateway, "13:10:00", .warning, "gateway"),
            ("[2026-12-19 13:10:05] Retrying Gemini Web request reason=连接失败 attempt=1/2", .gateway, "13:10:05", .warning, "gateway"),
            ("[2026-12-19 13:11:00] gateway_slow_request endpoint=/v1/messages model=neon elapsed_ms=95000", .gateway, "13:11:00", .warning, "slow_request"),
            ("[2026-12-19 13:11:10] gateway_request_cancelled status=499 endpoint=/v1/messages", .gateway, "13:11:10", .warning, "cancelled"),
            ("[2026-12-19 13:11:20] processSession continuation rejected model=carbon", .gateway, "13:11:20", .warning, "process_session"),
            ("[2027-01-01 12:00:00] Refusing auto-approval: model downgraded from carbon to helium", .approver, "12:00:00", .warning, "approver"),
            ("[2027-01-01 12:05:00] AUTO-HEAL: Gemini.app iRPC wedged", .approver, "12:05:00", .warning, "approver"),
            ("Suppressed post-emission upstream generation failure; evicting sticky chat", .gateway, nil, .warning, "gateway"),
            ("2027-01-01 20:58:56 WARNING gemini_web_gateway.stream_telemetry: gateway_request_error", .gateway, "20:58:56", .warning, "gemini_web_gateway.stream_telemetry"),
            ("2027-01-01 20:59:01,456 ERROR gemini_web_gateway.http_api: upstream timeout", .gateway, "20:59:01", .error, "gemini_web_gateway.http_api"),
            ("2027-01-01 21:00:00 INFO Server listening on 127.0.0.1:18090", .gateway, "21:00:00", .info, "gateway"),
        ]
        for (i, c) in cases.enumerated() {
            let e = tailer.parse(line: c.line, index: i, source: c.source)
            #expect(e.timestamp == c.ts && e.level == c.level && e.category == c.cat, "Failed for line: \(c.line)")
        }
    }

    @Test
    func tailWindowUTF8OversizedLineAndStatCacheInvalidation() throws {
        let dir = try TestHelpers.makeTempDir("log-tailer")
        defer { try? FileManager.default.removeItem(at: dir) }

        // UTF-8 mid-file seeking
        let utf8URL = dir.appendingPathComponent("utf8.log")
        let utf8Body = (0..<250).map { "请求第\($0)次处理状态：正常完成测试数据填充内容\n" }.joined() + "最终任务执行失败：上游超时\n"
        try Data(utf8Body.utf8).write(to: utf8URL)
        let utf8Entries = LogTailer(gatewayLogURL: utf8URL, maxTailBytes: 4096).tail(source: .gateway, maxLines: 5)
        #expect(utf8Entries.last?.level == .error && utf8Entries.last?.message.contains("失败") == true)

        // Byte window + maxLines + oversized line truncation
        let gwURL = dir.appendingPathComponent("gateway.log")
        let pad = String(repeating: "x", count: 60)
        try Data((0..<200).map { "2026-12-15 23:00:00.000 | INFO | test:line - entry-\($0) \(pad)\n" }.joined().utf8).write(to: gwURL)
        let win = LogTailer(gatewayLogURL: gwURL, maxTailBytes: 4096).tail(source: .gateway, maxLines: 10)
        #expect(win.count == 10 && win.first?.message.contains("entry-190") == true && win.last?.message.contains("entry-199") == true)

        let hugeURL = dir.appendingPathComponent("huge.log")
        try String(repeating: "X", count: 10_000).write(to: hugeURL, atomically: true, encoding: .utf8)
        let bounded = LogTailer(gatewayLogURL: hugeURL, maxTailBytes: 65_536, maxLineBytes: 1024).tail(source: .gateway, maxLines: 10)
        #expect(bounded.count == 1 && bounded[0].rawLine.utf8.count < 1200)

        // Stat cache short-circuit, append, atomic inode rotation, maxLines change, and removal
        let cacheURL = dir.appendingPathComponent("cache.log")
        try "2027-01-01 21:00:00 INFO gateway: first line\n".write(to: cacheURL, atomically: true, encoding: .utf8)
        let tailer = LogTailer(gatewayLogURL: cacheURL, approverLogURL: dir.appendingPathComponent("missing.log"))
        let first = tailer.tail(source: .gateway, maxLines: 50)
        #expect(first.count == 1 && tailer.diskReadCount(for: .gateway) == 1)
        #expect(tailer.tail(source: .gateway, maxLines: 50) == first && tailer.diskReadCount(for: .gateway) == 1)

        let fh = try FileHandle(forWritingTo: cacheURL)
        try fh.seekToEnd()
        fh.write(Data("2027-01-01 21:00:01 WARNING gateway: second line\n".utf8))
        try fh.close()
        #expect(tailer.tail(source: .gateway, maxLines: 50).count == 2 && tailer.diskReadCount(for: .gateway) == 2)

        try "2027-01-01 21:00:02 INFO gateway: first line\n2027-01-01 21:00:03 WARNING gateway: second line\n".write(to: cacheURL, atomically: true, encoding: .utf8)
        #expect(tailer.tail(source: .gateway, maxLines: 50).first?.timestamp == "21:00:02" && tailer.diskReadCount(for: .gateway) == 3)
        #expect(tailer.tail(source: .gateway, maxLines: 1).first?.timestamp == "21:00:03" && tailer.diskReadCount(for: .gateway) == 4)

        try FileManager.default.removeItem(at: cacheURL)
        #expect(tailer.tail(source: .gateway, maxLines: 50).isEmpty)
    }
}
