import XCTest
import SQLite3
@testable import GeminiWebCoreKit

final class MCPMonitorServiceTests: XCTestCase {
    private var tempDir: URL!

    override func setUp() {
        super.setUp()
        tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("mcp-monitor-tests-" + UUID().uuidString)
        try? FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    }

    override func tearDown() {
        if let tempDir {
            try? FileManager.default.removeItem(at: tempDir)
        }
        super.tearDown()
    }

    func testMissingDBsReturnsUnavailableZeroSnapshot() {
        let service = MCPMonitorService(
            homeDirectory: tempDir,
            operationDBURLs: [tempDir.appendingPathComponent("missing-ops.sqlite3")],
            cleanupDBURLs: [tempDir.appendingPathComponent("missing-cleanup.sqlite3")]
        )
        let snap = service.snapshot(now: 1_700_000_000)
        XCTAssertFalse(snap.available)
        XCTAssertEqual(snap.sourceLabel, "local")
        XCTAssertEqual(snap.operationsSummary.total, 0)
        XCTAssertEqual(snap.cleanupQueue.pending, 0)
        XCTAssertEqual(snap.artifactsTotal, 0)
    }

    func testDeduplicationCooldownsArtifactsAndCleanupDuePending() throws {
        let now: Double = 1_700_000_000
        let db1 = tempDir.appendingPathComponent("ops1.sqlite3")
        let db2 = tempDir.appendingPathComponent("ops2.sqlite3")
        let cleanupDB = tempDir.appendingPathComponent("cleanup.sqlite3")

        try createOperationsDB(at: db1) { db in
            exec(db, "INSERT INTO operations VALUES ('op-1', 'generate-image', 'running', 'draft', 'neon', 'web', NULL, 'pending', 100, 200)")
            exec(db, "INSERT INTO operations VALUES ('op-2', 'ask-gemini', 'completed', 'done', 'neon', 'web', NULL, 'ready', 100, 300)")
            exec(db, "INSERT INTO operation_artifacts VALUES ('op-1', '/tmp/a1.png', 'image/png', 150, 210)")
            exec(db, "INSERT INTO media_quota_cooldowns VALUES ('image', \(now + 120))")
            exec(db, "INSERT INTO media_quota_cooldowns VALUES ('video', \(now - 10))")
            exec(db, "INSERT INTO media_concurrency_slots VALUES ('image', 'op-1', \(now + 60))")
            exec(db, "INSERT INTO web_task_approval_claims VALUES ('c-1')")
            exec(db, "INSERT INTO mac_attached_task_chats VALUES ('m-1')")
        }

        try createOperationsDB(at: db2) { db in
            exec(db, "INSERT INTO operations VALUES ('op-1', 'generate-image', 'completed', 'done', 'neon', 'web', NULL, 'ready', 100, 500)")
            exec(db, "INSERT INTO operation_artifacts VALUES ('op-1', '/tmp/a2.png', 'image/png', 200, 510)")
        }

        try createCleanupDB(at: cleanupDB) { db in
            exec(db, "INSERT INTO cleanup VALUES ('1', 'pending', \(now - 5))")
            exec(db, "INSERT INTO cleanup VALUES ('2', 'pending', \(now + 600))")
            exec(db, "INSERT INTO cleanup VALUES ('3', 'completed', \(now - 100))")
            exec(db, "INSERT INTO cleanup VALUES ('4', 'retained', \(now + 900))")
        }

        let service = MCPMonitorService(
            homeDirectory: tempDir,
            operationDBURLs: [db1, db2],
            cleanupDBURLs: [cleanupDB]
        )
        let snap = service.snapshot(limit: 10, now: now)

        XCTAssertTrue(snap.available)
        XCTAssertEqual(snap.operationsSummary.total, 2)
        XCTAssertEqual(snap.operationsSummary.completed, 2)
        XCTAssertEqual(snap.operationsSummary.running, 0)
        XCTAssertEqual(snap.recentOperations.first?.operationId, "op-1")
        XCTAssertEqual(snap.recentOperations.first?.artifactCount, 2)
        XCTAssertEqual(snap.recentOperations.first?.artifactPath, "/tmp/a2.png")
        XCTAssertEqual(snap.artifactsTotal, 2)
        XCTAssertEqual(snap.activeCooldowns.map(\.mediaType), ["image"])
        XCTAssertEqual(snap.activeSlots.count, 1)
        XCTAssertEqual(snap.webApprovalClaims, 1)
        XCTAssertEqual(snap.macAttachedTaskChats, 1)
        XCTAssertEqual(snap.cleanupQueue.pending, 2)
        XCTAssertEqual(snap.cleanupQueue.duePending, 1)
        XCTAssertEqual(snap.cleanupQueue.completed, 1)
        XCTAssertEqual(snap.cleanupQueue.retained, 1)
    }

    func testDecodesLiveGatewayMCPStatusJSONPayload() throws {
        let json = """
        {
          "available": true,
          "operations_summary": {
            "total": 2,
            "running": 1,
            "partial": 0,
            "completed": 1,
            "failed": 0,
            "cancelled": 0
          },
          "by_tool": [
            {"operation": "generate-image", "total": 2, "completed": 1, "partial": 0, "running": 1, "failed": 0}
          ],
          "recent_operations": [
            {
              "operation_id": "op-10",
              "operation": "generate-image",
              "state": "running",
              "artifact_count": 0
            }
          ],
          "media_guards": {
            "active_cooldowns": [
              {"media_type": "image", "expires_at": 1700000100.0, "remaining_seconds": 42.5}
            ],
            "active_slots": [
              {"media_type": "image", "operation_id": "op-10", "expires_at": 1700000060.0}
            ]
          },
          "cleanup_queue": {
            "pending": 3,
            "due_pending": 1,
            "completed": 5,
            "retained": 2
          },
          "web_task_approval_claims": 1,
          "mac_attached_task_chats": 2,
          "artifacts_total": 4
        }
        """.data(using: .utf8)!

        let decoder = JSONDecoder()
        let snap = try decoder.decode(MCPMonitorSnapshot.self, from: json)

        XCTAssertTrue(snap.available)
        XCTAssertEqual(snap.sourceLabel, "gateway")
        XCTAssertEqual(snap.operationsSummary.total, 2)
        XCTAssertEqual(snap.recentOperations.first?.operationId, "op-10")
        XCTAssertNil(snap.recentOperations.first?.artifactPath)
        XCTAssertEqual(snap.activeCooldowns.count, 1)
        XCTAssertEqual(snap.activeCooldowns.first?.mediaType, "image")
        XCTAssertEqual(snap.activeCooldowns.first?.remainingSeconds, 43)
        XCTAssertEqual(snap.activeSlots.count, 1)
        XCTAssertEqual(snap.cleanupQueue.pending, 3)
        XCTAssertEqual(snap.cleanupQueue.duePending, 1)
        XCTAssertEqual(snap.cleanupQueue.completed, 5)
        XCTAssertEqual(snap.cleanupQueue.retained, 2)
        XCTAssertEqual(snap.webApprovalClaims, 1)
        XCTAssertEqual(snap.macAttachedTaskChats, 2)
        XCTAssertEqual(snap.artifactsTotal, 4)
    }

    func testWALModeOperationsDBReadsAfterWriterCloses() throws {
        let walDB = tempDir.appendingPathComponent("operations.sqlite3")

        var db: OpaquePointer?
        XCTAssertEqual(sqlite3_open(walDB.path, &db), SQLITE_OK)
        exec(db, "PRAGMA journal_mode = WAL;")
        exec(db, """
        CREATE TABLE operations (operation_id TEXT, operation TEXT, state TEXT, phase TEXT, requested_model TEXT, effective_backend TEXT, error_code TEXT, artifact_state TEXT, created_at REAL, updated_at REAL);
        CREATE TABLE operation_artifacts (operation_id TEXT, local_path TEXT, mime_type TEXT, created_at REAL, updated_at REAL);
        CREATE TABLE media_quota_cooldowns (media_type TEXT, expires_at REAL);
        CREATE TABLE media_concurrency_slots (media_type TEXT, operation_id TEXT, expires_at REAL);
        CREATE TABLE web_task_approval_claims (claim_id TEXT);
        CREATE TABLE mac_attached_task_chats (chat_id TEXT);
        """)
        exec(db, "INSERT INTO operations VALUES ('op-wal-1', 'ask-gemini', 'completed', 'done', 'neon', 'web', NULL, 'ready', 100, 200)")
        exec(db, "INSERT INTO operations VALUES ('op-wal-2', 'generate-image', 'running', 'draft', 'neon', 'web', NULL, 'pending', 150, 250)")
        exec(db, "PRAGMA wal_checkpoint(TRUNCATE);")
        sqlite3_close(db)

        for suffix in ["-wal", "-shm"] {
            let sidecar = URL(fileURLWithPath: walDB.path + suffix)
            if FileManager.default.fileExists(atPath: sidecar.path) {
                try FileManager.default.removeItem(at: sidecar)
            }
        }

        let service = MCPMonitorService(
            homeDirectory: tempDir,
            operationDBURLs: [walDB],
            cleanupDBURLs: []
        )
        let snap = service.snapshot(limit: 10, now: 1_700_000_000)

        XCTAssertTrue(snap.available)
        XCTAssertEqual(snap.operationsSummary.total, 2)
        XCTAssertEqual(snap.operationsSummary.completed, 1)
        XCTAssertEqual(snap.operationsSummary.running, 1)
        XCTAssertEqual(snap.recentOperations.first?.operationId, "op-wal-2")
    }

    func testLiveProductionArtifactSchemaWithoutTimestampColumns() throws {
        let liveDB = tempDir.appendingPathComponent("live-ops.sqlite3")
        var db: OpaquePointer?
        XCTAssertEqual(sqlite3_open(liveDB.path, &db), SQLITE_OK)
        defer { sqlite3_close(db) }
        exec(db, """
        CREATE TABLE operations (operation_id TEXT, operation TEXT, state TEXT, phase TEXT, requested_model TEXT, effective_backend TEXT, error_code TEXT, artifact_state TEXT, created_at REAL, updated_at REAL);
        CREATE TABLE operation_artifacts (operation_id TEXT, artifact_id TEXT, kind TEXT, mime_type TEXT, local_path TEXT, size_bytes INTEGER, sha256 TEXT);
        """)
        exec(db, "INSERT INTO operations VALUES ('op-live-1', 'gemini_run_task', 'completed', 'done', 'neon', 'web', NULL, 'verified', 100, 300)")
        exec(db, "INSERT INTO operation_artifacts VALUES ('op-live-1', 'art-1', 'report', 'text/markdown', '/tmp/report-1.md', 1024, 'abc')")
        exec(db, "INSERT INTO operation_artifacts VALUES ('op-live-1', 'art-2', 'image', 'image/png', '/tmp/img-2.png', 2048, 'def')")

        let service = MCPMonitorService(
            homeDirectory: tempDir,
            operationDBURLs: [liveDB],
            cleanupDBURLs: []
        )
        let snap = service.snapshot(limit: 10, now: 1_700_000_000)

        XCTAssertTrue(snap.available)
        XCTAssertEqual(snap.artifactsTotal, 2)
        XCTAssertEqual(snap.recentOperations.first?.artifactCount, 2)
        XCTAssertEqual(snap.recentOperations.first?.artifactPath, "/tmp/img-2.png")
        XCTAssertEqual(snap.recentOperations.first?.artifactMime, "image/png")
    }

    func testStateRootPrecedenceBeforeDshAndArtifactPathDeduplication() throws {
        let stateRoot = tempDir.appendingPathComponent(".local/state/gemini-web-mcp", isDirectory: true)
        let dshDir = stateRoot.appendingPathComponent("dsh", isDirectory: true)
        try FileManager.default.createDirectory(at: dshDir, withIntermediateDirectories: true)

        let rootOps = stateRoot.appendingPathComponent("operations.sqlite3")
        let dshOps = dshDir.appendingPathComponent("operations.sqlite3")
        let rootCleanup = stateRoot.appendingPathComponent("cleanup.sqlite3")

        try createOperationsDB(at: rootOps) { db in
            exec(db, "INSERT INTO operations VALUES ('op-root', 'gemini_ask', 'completed', 'done', 'neon', 'web', NULL, 'ready', 100, 400)")
            exec(db, "INSERT INTO operation_artifacts VALUES ('op-root', '/tmp/shared.png', 'image/png', 100, 400)")
        }
        try createOperationsDB(at: dshOps) { db in
            exec(db, "INSERT INTO operations VALUES ('op-dsh', 'gemini_run_task', 'completed', 'done', 'carbon', 'web', NULL, 'ready', 100, 200)")
            exec(db, "INSERT INTO operation_artifacts VALUES ('op-root', '/tmp/shared.png', 'image/png', 100, 400)")
        }
        try createCleanupDB(at: rootCleanup) { db in
            exec(db, "INSERT INTO cleanup VALUES ('c-1', 'pending', 1699999000)")
        }

        let service = MCPMonitorService(homeDirectory: tempDir)
        let opURLs = service.resolvedOperationDBURLs()
        let cleanupURLs = service.resolvedCleanupDBURLs()
        XCTAssertEqual(opURLs.first?.standardizedFileURL.path, rootOps.standardizedFileURL.path)
        XCTAssertEqual(opURLs.last?.standardizedFileURL.path, dshOps.standardizedFileURL.path)
        XCTAssertEqual(cleanupURLs.first?.standardizedFileURL.path, rootCleanup.standardizedFileURL.path)

        let snap = service.snapshot(limit: 10, now: 1_700_000_000)
        XCTAssertTrue(snap.available)
        XCTAssertEqual(snap.operationsSummary.total, 2)
        XCTAssertEqual(snap.artifactsTotal, 1)
        XCTAssertEqual(snap.cleanupQueue.pending, 1)
        XCTAssertEqual(snap.cleanupQueue.duePending, 1)
    }

    func testDecodesGatewayPayloadWithUnixObservedAtAndMissingArtifactCount() throws {
        let json = """
        {
          "available": true,
          "observed_at": 1700000000.0,
          "recent_operations": [
            {
              "operation_id": "op-no-count",
              "operation": "gemini_ask",
              "state": "completed"
            }
          ]
        }
        """.data(using: .utf8)!

        let snap = try JSONDecoder().decode(MCPMonitorSnapshot.self, from: json)
        XCTAssertEqual(snap.observedAt.timeIntervalSince1970, 1_700_000_000.0, accuracy: 0.01)
        XCTAssertEqual(snap.recentOperations.first?.artifactCount, 0)
    }

    func testDecodesGatewayPayloadWithFractionalAndStandardISO8601ObservedAt() throws {
        let fractionalJSON = """
        {
          "available": true,
          "observed_at": "2027-01-01T09:15:30.456Z"
        }
        """.data(using: .utf8)!
        let fractionalSnap = try JSONDecoder().decode(MCPMonitorSnapshot.self, from: fractionalJSON)
        XCTAssertEqual(fractionalSnap.observedAt.timeIntervalSince1970, 1_798_794_930.456, accuracy: 0.01)

        let standardJSON = """
        {
          "available": true,
          "observed_at": "2027-01-01T09:15:30Z"
        }
        """.data(using: .utf8)!
        let standardSnap = try JSONDecoder().decode(MCPMonitorSnapshot.self, from: standardJSON)
        XCTAssertEqual(standardSnap.observedAt.timeIntervalSince1970, 1_798_794_930.0, accuracy: 0.01)
    }

    private func exec(_ db: OpaquePointer?, _ sql: String) {
        XCTAssertEqual(sqlite3_exec(db, sql, nil, nil, nil), SQLITE_OK)
    }

    private func createOperationsDB(at url: URL, populate: (OpaquePointer?) -> Void) throws {
        var db: OpaquePointer?
        XCTAssertEqual(sqlite3_open(url.path, &db), SQLITE_OK)
        defer { sqlite3_close(db) }
        let schema = """
        CREATE TABLE operations (operation_id TEXT, operation TEXT, state TEXT, phase TEXT, requested_model TEXT, effective_backend TEXT, error_code TEXT, artifact_state TEXT, created_at REAL, updated_at REAL);
        CREATE TABLE operation_artifacts (operation_id TEXT, local_path TEXT, mime_type TEXT, created_at REAL, updated_at REAL);
        CREATE TABLE media_quota_cooldowns (media_type TEXT, expires_at REAL);
        CREATE TABLE media_concurrency_slots (media_type TEXT, operation_id TEXT, expires_at REAL);
        CREATE TABLE web_task_approval_claims (claim_id TEXT);
        CREATE TABLE mac_attached_task_chats (chat_id TEXT);
        """
        exec(db, schema)
        populate(db)
    }

    private func createCleanupDB(at url: URL, populate: (OpaquePointer?) -> Void) throws {
        var db: OpaquePointer?
        XCTAssertEqual(sqlite3_open(url.path, &db), SQLITE_OK)
        defer { sqlite3_close(db) }
        let schema = "CREATE TABLE cleanup (id TEXT, state TEXT, delete_at REAL);"
        exec(db, schema)
        populate(db)
    }
}
