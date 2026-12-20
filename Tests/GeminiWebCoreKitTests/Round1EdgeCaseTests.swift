import Darwin
import Foundation
import XCTest
@testable import GeminiWebCoreKit

final class Round1EdgeCaseTests: XCTestCase {
    private var tempDir: URL!

    override func setUpWithError() throws {
        tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("gwa-round1-edge-tests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: tempDir)
    }

    func testSecureFileIOReadAndWriteEdgeCases() throws {
        let missingURL = tempDir.appendingPathComponent("missing.json")
        XCTAssertThrowsError(try SecureFileIO.readRegularFileNoFollow(missingURL)) { error in
            guard case let SecureFileIOError.posixFailure(op, errnoVal) = error else {
                XCTFail("Expected posixFailure, got \(error)")
                return
            }
            XCTAssertEqual(op, "open")
            XCTAssertEqual(errnoVal, ENOENT)
        }

        let dirURL = tempDir.appendingPathComponent("subdir")
        try FileManager.default.createDirectory(at: dirURL, withIntermediateDirectories: true)
        XCTAssertThrowsError(try SecureFileIO.readRegularFileNoFollow(dirURL)) { error in
            guard case let SecureFileIOError.notRegularFile(url) = error else {
                XCTFail("Expected notRegularFile, got \(error)")
                return
            }
            XCTAssertEqual(url.path, dirURL.path)
        }

        let largeFileURL = tempDir.appendingPathComponent("large.bin")
        try Data(repeating: 0x42, count: 128).write(to: largeFileURL)
        XCTAssertThrowsError(try SecureFileIO.readRegularFileNoFollow(largeFileURL, maxBytes: 64)) { error in
            guard case let SecureFileIOError.fileTooLarge(url, size, maxBytes) = error else {
                XCTFail("Expected fileTooLarge, got \(error)")
                return
            }
            XCTAssertEqual(url.path, largeFileURL.path)
            XCTAssertEqual(size, 128)
            XCTAssertEqual(maxBytes, 64)
        }

        let outsideTarget = tempDir.appendingPathComponent("outside.json")
        try "{}".write(to: outsideTarget, atomically: true, encoding: .utf8)
        let symlinkDir = tempDir.appendingPathComponent("symlink-dir")
        try FileManager.default.createSymbolicLink(at: symlinkDir, withDestinationURL: dirURL)
        XCTAssertThrowsError(try SecureFileIO.writeAtomicPrivateFile(Data("x".utf8), to: symlinkDir.appendingPathComponent("a.json"))) { error in
            guard case SecureFileIOError.symlinkRefused = error else {
                XCTFail("Expected symlinkRefused for symlink ancestor dir, got \(error)")
                return
            }
        }

        let fileURL = tempDir.appendingPathComponent("atomic.json")
        try SecureFileIO.writeAtomicPrivateFile(Data("{\"b\":1,\"a\":2}".utf8), to: fileURL)
        let readBack = try SecureFileIO.readRegularFileNoFollow(fileURL)
        XCTAssertEqual(String(data: readBack, encoding: .utf8), "{\"b\":1,\"a\":2}")
    }

    func testStudioLocalizationCatalogFallbackAndPatternMatching() {
        XCTAssertEqual(StudioLocalizationCatalog.translate("Raw English", to: .en), "Raw English")
        XCTAssertEqual(StudioLocalizationCatalog.translate("Raw English", to: .zhHans), "Raw English")
        XCTAssertEqual(StudioLocalizationCatalog.translate("Unmatched runtime message", to: .ja), "Unmatched runtime message")

        let translatedUpdate = StudioLocalizationCatalog.translate("Update 1.2.3 Available", to: .es)
        XCTAssertFalse(translatedUpdate.isEmpty)
        XCTAssertNotEqual(translatedUpdate, "Update 1.2.3 Available")

        XCTAssertEqual(AppLanguageMode.system.displayName(in: .en), "Follow System")
        XCTAssertEqual(AppLanguageMode.system.displayName(in: .zhHans), "跟随系统")
        XCTAssertEqual(AppLanguageMode.es.displayName(in: .es), "Español")
        XCTAssertTrue(ResolvedStudioLanguage.zhHans.isChinese)
        XCTAssertTrue(ResolvedStudioLanguage.zhHant.isChinese)
        XCTAssertFalse(ResolvedStudioLanguage.en.isChinese)
    }

    func testMenuBarStatusSummaryNegativeCountsAndDegradedBadge() throws {
        let healthJSON = """
        {
          "status": "degraded",
          "service": "gemini-web-api",
          "version": "0.1.22",
          "client_initialized": true,
          "auth_status": "expired",
          "web_task_approvals_enabled": false,
          "task_approval_watcher_running": false,
          "task_prefer_conversation_allow": true,
          "mac_app_approvals_enabled": false,
          "chat_only": false,
          "automatic_transport_fallback": true,
          "temporary_chat": false,
          "process_session_models": [],
          "process_session_max_prompt_bytes": 65536,
          "process_session_cooldowns": {},
          "auth_required": false,
          "prompt_cache_ttl_seconds": 300,
          "sticky_sessions": 0,
          "sticky_chats": 0,
          "sticky_hits": 0,
          "sticky_misses": 0,
          "concurrency": {"max": 4, "active": 2, "queued": 3, "rejected": 0}
        }
        """.data(using: .utf8)!
        let decoder = JSONDecoder()
        let health = try decoder.decode(GatewayHealth.self, from: healthJSON)
        let degradedBusy = MenuBarStatusSummary.evaluate(isGatewayOnline: true, health: health, queue: nil)
        XCTAssertEqual(degradedBusy.iconState, .degraded)
        XCTAssertTrue(degradedBusy.authNeedsAttention)
        XCTAssertEqual(degradedBusy.badgeLabel, "2·3")

        let queueJSON = """
        {
          "concurrency": {"max": 4, "active": -1, "queued": 0, "rejected": 0},
          "running": [],
          "queued": []
        }
        """.data(using: .utf8)!
        let queueNegative = try decoder.decode(GatewayQueueSnapshot.self, from: queueJSON)
        let onlineIdle = MenuBarStatusSummary.evaluate(isGatewayOnline: true, health: nil, queue: queueNegative)
        XCTAssertEqual(onlineIdle.iconState, .onlineIdle)
        XCTAssertEqual(onlineIdle.activeCount, 0)
        XCTAssertEqual(onlineIdle.queuedCount, 0)
        XCTAssertNil(onlineIdle.badgeLabel)
    }

    func testPermissionGuidePlacementEdgeCases() {
        XCTAssertEqual(PermissionGuidePlacement.stage(for: .fullDiskAccess, settingsWindowTitle: nil), .readyToDrop)
        XCTAssertEqual(
            PermissionGuidePlacement.stage(for: .fullDiskAccess, settingsWindowTitle: "Privacy & Security"),
            .navigateToSubpane
        )
        XCTAssertEqual(
            PermissionGuidePlacement.stage(for: .fullDiskAccess, settingsWindowTitle: "Full Disk Access"),
            .readyToDrop
        )
        XCTAssertEqual(PermissionGuidePlacement.needsOrdering(guide: 1, above: 99, frontToBack: [1, 2]), false)
        XCTAssertEqual(PermissionGuidePlacement.needsOrdering(guide: 1, above: 2, frontToBack: [1, 2]), false)
        XCTAssertEqual(PermissionGuidePlacement.needsOrdering(guide: 2, above: 1, frontToBack: [1, 2]), true)
    }

    func testTaskCancellationPropagatesInOfflineCheck() async {
        let task = Task<Bool, Never> {
            try? await Task.sleep(nanoseconds: 50_000_000)
            return Task.isCancelled
        }
        task.cancel()
        let wasCancelled = await task.value
        XCTAssertTrue(wasCancelled)
    }
}
