import Foundation
import XCTest
@testable import GeminiWebCoreKit

final class LogTailerTests: XCTestCase {
    private var tempDir: URL!

    override func setUpWithError() throws {
        tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("log-tailer-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        if let tempDir {
            try? FileManager.default.removeItem(at: tempDir)
        }
    }

    func testParseLoguruAndApproverLines() {
        let tailer = LogTailer()

        let loguru = tailer.parse(
            line: "2026-12-15 23:22:47.391 | SUCCESS  | gemini_webapi.client:init:346 - Session ready",
            index: 0,
            source: .gateway
        )
        XCTAssertEqual(loguru.timestamp, "23:22:47")
        XCTAssertEqual(loguru.level, .success)
        XCTAssertEqual(loguru.category, "gemini_webapi.client:init:346")
        XCTAssertEqual(loguru.message, "Session ready")

        let approved = tailer.parse(
            line: "[APPROVED] Always allow clicked on Gemini.app",
            index: 1,
            source: .approver
        )
        XCTAssertEqual(approved.level, .success)
        XCTAssertEqual(approved.category, "approver")

        let warn = tailer.parse(
            line: "WARNING: Retrying confirmed chat request reason=timeout",
            index: 2,
            source: .gateway
        )
        XCTAssertEqual(warn.level, .warning)

        let err = tailer.parse(
            line: "Chat retries exhausted after 3 attempts",
            index: 3,
            source: .gateway
        )
        XCTAssertEqual(err.level, .error)

        let errAccess = tailer.parse(
            line: "ERROR: access denied reading session",
            index: 4,
            source: .gateway
        )
        XCTAssertEqual(errAccess.level, .error)

        let unverified = tailer.parse(
            line: "[UNVERIFIED] Clicked allow | card still visible | retry pending",
            index: 5,
            source: .approver
        )
        XCTAssertEqual(unverified.level, .warning)
        XCTAssertEqual(unverified.category, "approver")
        XCTAssertNil(unverified.timestamp)

        let nonLoguruPipes = tailer.parse(
            line: "component | not-a-level | payload with pipes",
            index: 6,
            source: .gateway
        )
        XCTAssertEqual(nonLoguruPipes.level, .info)
        XCTAssertNil(nonLoguruPipes.timestamp)
        XCTAssertEqual(nonLoguruPipes.category, "gateway")
        XCTAssertEqual(nonLoguruPipes.message, "component | not-a-level | payload with pipes")
    }

    func testParseBracketTimestampedApproverWarningsAndBanners() {
        let tailer = LogTailer()

        let warning = tailer.parse(
            line: "[2026-12-17 14:23:05] WARNING: Accessibility permission missing for Gemini.app",
            index: 0,
            source: .approver
        )
        XCTAssertEqual(warning.timestamp, "14:23:05")
        XCTAssertEqual(warning.level, .warning)
        XCTAssertEqual(warning.message, "WARNING: Accessibility permission missing for Gemini.app")

        let banner = tailer.parse(
            line: "[2026-12-17 14:23:06] gemini-auto-approve v0.1.5 watching Gemini.app",
            index: 1,
            source: .approver
        )
        XCTAssertEqual(banner.timestamp, "14:23:06")
        XCTAssertEqual(banner.level, .success)
        XCTAssertEqual(banner.category, "lifecycle")
        XCTAssertEqual(banner.message, "gemini-auto-approve v0.1.5 watching Gemini.app")

        let approved = tailer.parse(
            line: "[2026-12-17 14:23:07] [APPROVED] Always allow clicked on Gemini.app",
            index: 2,
            source: .approver
        )
        XCTAssertEqual(approved.timestamp, "14:23:07")
        XCTAssertEqual(approved.level, .success)
        XCTAssertEqual(approved.category, "approver")
        XCTAssertEqual(approved.message, "[APPROVED] Always allow clicked on Gemini.app")

        let unverified = tailer.parse(
            line: "[2026-12-17 14:23:08] [UNVERIFIED] Button still visible after click",
            index: 3,
            source: .approver
        )
        XCTAssertEqual(unverified.timestamp, "14:23:08")
        XCTAssertEqual(unverified.level, .warning)
        XCTAssertEqual(unverified.category, "approver")
        XCTAssertEqual(unverified.message, "[UNVERIFIED] Button still visible after click")

        let errorLine = tailer.parse(
            line: "[2026-12-17 14:23:09] ERROR: AXUIElement copy failed",
            index: 4,
            source: .approver
        )
        XCTAssertEqual(errorLine.timestamp, "14:23:09")
        XCTAssertEqual(errorLine.level, .error)
        XCTAssertEqual(errorLine.message, "ERROR: AXUIElement copy failed")

        let infoLine = tailer.parse(
            line: "[2026-12-17 14:23:10] Idle scan complete",
            index: 5,
            source: .approver
        )
        XCTAssertEqual(infoLine.timestamp, "14:23:10")
        XCTAssertEqual(infoLine.level, .info)
        XCTAssertEqual(infoLine.message, "Idle scan complete")
    }

    func testTailPreservesUTF8ChineseLinesWhenSeekingMidFile() throws {
        let logURL = tempDir.appendingPathComponent("utf8.log")
        var content = ""
        for idx in 0..<250 {
            content += "请求第\(idx)次处理状态：正常完成测试数据填充内容\n"
        }
        content += "最终任务执行失败：上游超时\n"
        try Data(content.utf8).write(to: logURL)

        let tailer = LogTailer(gatewayLogURL: logURL, maxTailBytes: 4096)
        let entries = tailer.tail(source: .gateway, maxLines: 5)
        XCTAssertEqual(entries.last?.level, .error)
        XCTAssertTrue(entries.last?.message.contains("失败") == true)
    }

    func testTailRespectsByteWindowAndMaxLines() throws {
        let logURL = tempDir.appendingPathComponent("gateway.log")
        var content = ""
        for idx in 0..<200 {
            content += "2026-12-15 23:00:00.000 | INFO     | test:line - entry-\(idx) \(String(repeating: "x", count: 60))\n"
        }
        try Data(content.utf8).write(to: logURL)

        let tailer = LogTailer(gatewayLogURL: logURL, maxTailBytes: 4096)
        let entries = tailer.tail(source: .gateway, maxLines: 10)
        XCTAssertEqual(entries.count, 10)
        XCTAssertTrue(entries.last?.message.contains("entry-199") == true)
        XCTAssertTrue(entries.first?.message.contains("entry-190") == true)
    }

    func testParseGateway022To024LogPatterns() {
        let tailer = LogTailer()

        let gwErr = tailer.parse(
            line: "[2026-12-19 06:10:00] gateway_request_error model=gemini-2.5-pro status=502",
            index: 0,
            source: .gateway
        )
        XCTAssertEqual(gwErr.level, .error)
        XCTAssertEqual(gwErr.category, "gateway")
        XCTAssertEqual(gwErr.timestamp, "06:10:00")

        let refusal = tailer.parse(
            line: "[2026-12-19 06:11:00] Retrying canned refusal attempt=1/2",
            index: 1,
            source: .gateway
        )
        XCTAssertEqual(refusal.level, .warning)
        XCTAssertEqual(refusal.category, "canned_refusal")
        XCTAssertEqual(refusal.timestamp, "06:11:00")

        let toolAmnesia = tailer.parse(
            line: "[2026-12-19 13:02:11] Retrying tool-amnesia refusal model=helium attempt=1/2",
            index: 2,
            source: .gateway
        )
        XCTAssertEqual(toolAmnesia.level, .warning)
        XCTAssertEqual(toolAmnesia.category, "tool_amnesia")
        XCTAssertEqual(toolAmnesia.timestamp, "13:02:11")

        let truncated = tailer.parse(
            line: "[2026-12-19 12:41:02] Skipping scan reason=tree_truncated",
            index: 3,
            source: .approver
        )
        XCTAssertEqual(truncated.level, .warning)
        XCTAssertEqual(truncated.category, "approver")
        XCTAssertEqual(truncated.timestamp, "12:41:02")

        // Retry warnings whose reason contains "failed:" or "失败" must stay .warning, not false .error
        let confirmedRetry = tailer.parse(
            line: "[2026-12-19 13:10:00] Retrying confirmed Chat generation failure reason=failed: upstream timeout",
            index: 4,
            source: .gateway
        )
        XCTAssertEqual(confirmedRetry.level, .warning)

        let webRetryZH = tailer.parse(
            line: "[2026-12-19 13:10:05] Retrying Gemini Web request reason=连接失败 attempt=1/2",
            index: 5,
            source: .gateway
        )
        XCTAssertEqual(webRetryZH.level, .warning)

        let slowReq = tailer.parse(
            line: "[2026-12-19 13:11:00] gateway_slow_request endpoint=/v1/messages model=neon elapsed_ms=95000",
            index: 6,
            source: .gateway
        )
        XCTAssertEqual(slowReq.level, .warning)
        XCTAssertEqual(slowReq.category, "slow_request")

        let cancelled = tailer.parse(
            line: "[2026-12-19 13:11:10] gateway_request_cancelled status=499 endpoint=/v1/messages model=helium",
            index: 7,
            source: .gateway
        )
        XCTAssertEqual(cancelled.level, .warning)
        XCTAssertEqual(cancelled.category, "cancelled")

        let psRejected = tailer.parse(
            line: "[2026-12-19 13:11:20] processSession continuation rejected model=carbon falling back to fresh chat",
            index: 8,
            source: .gateway
        )
        XCTAssertEqual(psRejected.level, .warning)
        XCTAssertEqual(psRejected.category, "process_session")
    }

    func testTailBoundsOversizedLine() throws {
        let logURL = tempDir.appendingPathComponent("huge.log")
        let oversized = String(repeating: "X", count: 10_000)
        try oversized.write(to: logURL, atomically: true, encoding: .utf8)

        let tailer = LogTailer(gatewayLogURL: logURL, approverLogURL: logURL, maxTailBytes: 65_536, maxLineBytes: 1024)
        let entries = tailer.tail(source: .gateway, maxLines: 10)
        XCTAssertEqual(entries.count, 1)
        XCTAssertLessThan(entries[0].rawLine.utf8.count, 1200)
    }

    func testParseApproverDowngradeAutoHealAndSuppressedPostEmissionWarnings() {
        let tailer = LogTailer()

        let downgrade = tailer.parse(
            line: "[2027-01-01 12:00:00] Refusing auto-approval: conversation model unexpectedly downgraded from carbon to helium",
            index: 0,
            source: .approver
        )
        XCTAssertEqual(downgrade.level, .warning)
        XCTAssertEqual(downgrade.category, "approver")

        let autoHeal = tailer.parse(
            line: "[2027-01-01 12:05:00] AUTO-HEAL: Gemini.app iRPC wedged, deferring restart",
            index: 1,
            source: .approver
        )
        XCTAssertEqual(autoHeal.level, .warning)
        XCTAssertEqual(autoHeal.category, "approver")

        let suppressed = tailer.parse(
            line: "Suppressed post-emission upstream generation failure; evicting sticky chat",
            index: 2,
            source: .gateway
        )
        XCTAssertNil(suppressed.timestamp)
        XCTAssertEqual(suppressed.level, .warning)
        XCTAssertEqual(suppressed.category, "gateway")
    }

    func testParsePythonStdlibTimestampedGatewayLines() {
        let tailer = LogTailer()

        let warnLine = tailer.parse(
            line: "2027-01-01 20:58:56 WARNING gemini_web_gateway.stream_telemetry: gateway_request_error model=neon status=502",
            index: 0,
            source: .gateway
        )
        XCTAssertEqual(warnLine.timestamp, "20:58:56")
        XCTAssertEqual(warnLine.level, .warning)
        XCTAssertEqual(warnLine.category, "gemini_web_gateway.stream_telemetry")
        XCTAssertEqual(warnLine.message, "gateway_request_error model=neon status=502")

        let errWithMs = tailer.parse(
            line: "2027-01-01 20:59:01,456 ERROR gemini_web_gateway.http_api: upstream timeout",
            index: 1,
            source: .gateway
        )
        XCTAssertEqual(errWithMs.timestamp, "20:59:01")
        XCTAssertEqual(errWithMs.level, .error)
        XCTAssertEqual(errWithMs.category, "gemini_web_gateway.http_api")
        XCTAssertEqual(errWithMs.message, "upstream timeout")

        let infoWithoutLogger = tailer.parse(
            line: "2027-01-01 21:00:00 INFO Server listening on 127.0.0.1:18090",
            index: 2,
            source: .gateway
        )
        XCTAssertEqual(infoWithoutLogger.timestamp, "21:00:00")
        XCTAssertEqual(infoWithoutLogger.level, .info)
        XCTAssertEqual(infoWithoutLogger.category, "gateway")
        XCTAssertEqual(infoWithoutLogger.message, "Server listening on 127.0.0.1:18090")
    }

    func testTailStatCacheShortCircuitsUnchangedFileAndInvalidatesOnChangeOrRotation() throws {
        let logFile = tempDir.appendingPathComponent("gateway.log")
        try "2027-01-01 21:00:00 INFO gateway: first line\n".write(to: logFile, atomically: true, encoding: .utf8)

        let tailer = LogTailer(gatewayLogURL: logFile, approverLogURL: tempDir.appendingPathComponent("approver.log"))

        let first = tailer.tail(source: .gateway, maxLines: 50)
        XCTAssertEqual(first.count, 1)
        XCTAssertEqual(tailer.diskReadCount(for: .gateway), 1)

        // Second call on identical file must hit stat cache without re-reading disk.
        let second = tailer.tail(source: .gateway, maxLines: 50)
        XCTAssertEqual(second, first)
        XCTAssertEqual(tailer.diskReadCount(for: .gateway), 1)

        // Appending a new line changes size -> invalidates cache.
        let fh = try FileHandle(forWritingTo: logFile)
        try fh.seekToEnd()
        fh.write(Data("2027-01-01 21:00:01 WARNING gateway: second line\n".utf8))
        try fh.close()

        let third = tailer.tail(source: .gateway, maxLines: 50)
        XCTAssertEqual(third.count, 2)
        XCTAssertEqual(third[1].level, .warning)
        XCTAssertEqual(tailer.diskReadCount(for: .gateway), 2)

        // Atomic rotation with a new file of identical byte length changes inode -> invalidates cache.
        let rotatedContent = "2027-01-01 21:00:02 INFO gateway: first line\n2027-01-01 21:00:03 WARNING gateway: second line\n"
        try rotatedContent.write(to: logFile, atomically: true, encoding: .utf8)
        let fourth = tailer.tail(source: .gateway, maxLines: 50)
        XCTAssertEqual(fourth.count, 2)
        XCTAssertEqual(fourth[0].timestamp, "21:00:02")
        XCTAssertEqual(tailer.diskReadCount(for: .gateway), 3)

        // Changing maxLines invalidates cache.
        let fifth = tailer.tail(source: .gateway, maxLines: 1)
        XCTAssertEqual(fifth.count, 1)
        XCTAssertEqual(fifth[0].timestamp, "21:00:03")
        XCTAssertEqual(tailer.diskReadCount(for: .gateway), 4)

        // Removing the file clears cache and returns empty.
        try FileManager.default.removeItem(at: logFile)
        XCTAssertTrue(tailer.tail(source: .gateway, maxLines: 50).isEmpty)
    }
}
