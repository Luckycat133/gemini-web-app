import Foundation
import SQLite3
import Testing
@testable import GeminiWebCoreKit

struct MCPMonitorServiceTests {
    private static let opsSchema = """
    CREATE TABLE operations (operation_id TEXT, operation TEXT, state TEXT, phase TEXT, requested_model TEXT, effective_backend TEXT, error_code TEXT, artifact_state TEXT, created_at REAL, updated_at REAL);
    CREATE TABLE operation_artifacts (operation_id TEXT, local_path TEXT, mime_type TEXT, created_at REAL, updated_at REAL);
    CREATE TABLE media_quota_cooldowns (media_type TEXT, expires_at REAL);
    CREATE TABLE media_concurrency_slots (media_type TEXT, operation_id TEXT, expires_at REAL);
    CREATE TABLE web_task_approval_claims (claim_id TEXT);
    CREATE TABLE mac_attached_task_chats (chat_id TEXT);
    """

    private func makeDB(at url: URL, schema: String, sql: [String]) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        var db: OpaquePointer?
        #expect(sqlite3_open(url.path, &db) == SQLITE_OK)
        defer { sqlite3_close(db) }
        #expect(sqlite3_exec(db, schema, nil, nil, nil) == SQLITE_OK)
        for stmt in sql { #expect(sqlite3_exec(db, stmt, nil, nil, nil) == SQLITE_OK) }
    }

    @Test
    func missingDBsDeduplicationCooldownsCleanupAndProductionSchemas() throws {
        let dir = try TestHelpers.makeTempDir("mcp-monitor")
        defer { try? FileManager.default.removeItem(at: dir) }
        let now: Double = 1_700_000_000

        // Missing DBs
        let missing = MCPMonitorService(homeDirectory: dir, operationDBURLs: [dir.appendingPathComponent("missing.db")], cleanupDBURLs: []).snapshot(now: now)
        #expect(!missing.available && missing.sourceLabel == "local" && missing.operationsSummary.total == 0)

        // Multi-DB dedup + cooldowns + slots + cleanup
        let db1 = dir.appendingPathComponent("ops1.sqlite3"), db2 = dir.appendingPathComponent("ops2.sqlite3"), cln = dir.appendingPathComponent("cleanup.sqlite3")
        try makeDB(at: db1, schema: Self.opsSchema, sql: [
            "INSERT INTO operations VALUES ('op-1', 'generate-image', 'running', 'draft', 'neon', 'web', NULL, 'pending', 100, 200)",
            "INSERT INTO operations VALUES ('op-2', 'ask-gemini', 'completed', 'done', 'neon', 'web', NULL, 'ready', 100, 300)",
            "INSERT INTO operation_artifacts VALUES ('op-1', '/tmp/a1.png', 'image/png', 150, 210)",
            "INSERT INTO media_quota_cooldowns VALUES ('image', \(now + 120))",
            "INSERT INTO media_quota_cooldowns VALUES ('video', \(now - 10))",
            "INSERT INTO media_concurrency_slots VALUES ('image', 'op-1', \(now + 60))",
            "INSERT INTO web_task_approval_claims VALUES ('c-1')",
            "INSERT INTO mac_attached_task_chats VALUES ('m-1')",
        ])
        try makeDB(at: db2, schema: Self.opsSchema, sql: [
            "INSERT INTO operations VALUES ('op-1', 'generate-image', 'completed', 'done', 'neon', 'web', NULL, 'ready', 100, 500)",
            "INSERT INTO operation_artifacts VALUES ('op-1', '/tmp/a2.png', 'image/png', 200, 510)",
        ])
        try makeDB(at: cln, schema: "CREATE TABLE cleanup (id TEXT, state TEXT, delete_at REAL);", sql: [
            "INSERT INTO cleanup VALUES ('1', 'pending', \(now - 5))",
            "INSERT INTO cleanup VALUES ('2', 'pending', \(now + 600))",
            "INSERT INTO cleanup VALUES ('3', 'completed', \(now - 100))",
            "INSERT INTO cleanup VALUES ('4', 'retained', \(now + 900))",
        ])
        let snap = MCPMonitorService(homeDirectory: dir, operationDBURLs: [db1, db2], cleanupDBURLs: [cln]).snapshot(limit: 10, now: now)
        #expect(snap.available && snap.operationsSummary.total == 2 && snap.operationsSummary.completed == 2 && snap.operationsSummary.running == 0)
        #expect(snap.recentOperations.first?.operationId == "op-1" && snap.recentOperations.first?.artifactPath == "/tmp/a2.png" && snap.artifactsTotal == 2)
        #expect(snap.activeCooldowns.map(\.mediaType) == ["image"] && snap.activeSlots.count == 1 && snap.webApprovalClaims == 1 && snap.macAttachedTaskChats == 1)
        #expect(snap.cleanupQueue.pending == 2 && snap.cleanupQueue.duePending == 1 && snap.cleanupQueue.completed == 1 && snap.cleanupQueue.retained == 1)

        // WAL mode + artifact table without timestamp columns
        let walDB = dir.appendingPathComponent("wal.sqlite3")
        try makeDB(at: walDB, schema: "PRAGMA journal_mode = WAL;\nCREATE TABLE operations (operation_id TEXT, operation TEXT, state TEXT, phase TEXT, requested_model TEXT, effective_backend TEXT, error_code TEXT, artifact_state TEXT, created_at REAL, updated_at REAL);\nCREATE TABLE operation_artifacts (operation_id TEXT, artifact_id TEXT, kind TEXT, mime_type TEXT, local_path TEXT, size_bytes INTEGER, sha256 TEXT);", sql: [
            "INSERT INTO operations VALUES ('op-live-1', 'gemini_run_task', 'completed', 'done', 'neon', 'web', NULL, 'verified', 100, 300)",
            "INSERT INTO operation_artifacts VALUES ('op-live-1', 'art-1', 'report', 'text/markdown', '/tmp/r1.md', 1024, 'abc')",
            "INSERT INTO operation_artifacts VALUES ('op-live-1', 'art-2', 'image', 'image/png', '/tmp/i2.png', 2048, 'def')",
            "PRAGMA wal_checkpoint(TRUNCATE);",
        ])
        for s in ["-wal", "-shm"] { try? FileManager.default.removeItem(atPath: walDB.path + s) }
        let walSnap = MCPMonitorService(homeDirectory: dir, operationDBURLs: [walDB], cleanupDBURLs: []).snapshot(limit: 10, now: now)
        #expect(walSnap.available && walSnap.artifactsTotal == 2 && walSnap.recentOperations.first?.artifactPath == "/tmp/i2.png" && walSnap.recentOperations.first?.artifactMime == "image/png")

        // State-root precedence before dsh/ + cross-DB artifact path dedup
        let rootOps = dir.appendingPathComponent(".local/state/gemini-web-mcp/operations.sqlite3")
        let dshOps = dir.appendingPathComponent(".local/state/gemini-web-mcp/dsh/operations.sqlite3")
        let rootCln = dir.appendingPathComponent(".local/state/gemini-web-mcp/cleanup.sqlite3")
        try makeDB(at: rootOps, schema: Self.opsSchema, sql: ["INSERT INTO operations VALUES ('op-root', 'gemini_ask', 'completed', 'done', 'neon', 'web', NULL, 'ready', 100, 400)", "INSERT INTO operation_artifacts VALUES ('op-root', '/tmp/shared.png', 'image/png', 100, 400)"])
        try makeDB(at: dshOps, schema: Self.opsSchema, sql: ["INSERT INTO operations VALUES ('op-dsh', 'gemini_run_task', 'completed', 'done', 'carbon', 'web', NULL, 'ready', 100, 200)", "INSERT INTO operation_artifacts VALUES ('op-root', '/tmp/shared.png', 'image/png', 100, 400)"])
        try makeDB(at: rootCln, schema: "CREATE TABLE cleanup (id TEXT, state TEXT, delete_at REAL);", sql: ["INSERT INTO cleanup VALUES ('c-1', 'pending', 1699999000)"])
        let svc = MCPMonitorService(homeDirectory: dir)
        #expect(svc.resolvedOperationDBURLs().first?.standardizedFileURL.path == rootOps.standardizedFileURL.path)
        #expect(svc.resolvedOperationDBURLs().last?.standardizedFileURL.path == dshOps.standardizedFileURL.path)
        let merged = svc.snapshot(limit: 10, now: now)
        #expect(merged.operationsSummary.total == 2 && merged.artifactsTotal == 1 && merged.cleanupQueue.duePending == 1)
    }

    @Test
    func decodesGatewayJSONPayloadsAndObservedAtFormats() throws {
        let dec = JSONDecoder()
        let full = try dec.decode(MCPMonitorSnapshot.self, from: Data(#"{"available":true,"operations_summary":{"total":2,"running":1,"partial":0,"completed":1,"failed":0,"cancelled":0},"by_tool":[{"operation":"generate-image","total":2,"completed":1,"partial":0,"running":1,"failed":0}],"recent_operations":[{"operation_id":"op-10","operation":"generate-image","state":"running","artifact_count":0}],"media_guards":{"active_cooldowns":[{"media_type":"image","expires_at":1700000100.0,"remaining_seconds":42.5}],"active_slots":[{"media_type":"image","operation_id":"op-10","expires_at":1700000060.0}]},"cleanup_queue":{"pending":3,"due_pending":1,"completed":5,"retained":2},"web_task_approval_claims":1,"mac_attached_task_chats":2,"artifacts_total":4}"#.utf8))
        #expect(full.available && full.sourceLabel == "gateway" && full.activeCooldowns.first?.remainingSeconds == 43 && full.artifactsTotal == 4)

        let unix = try dec.decode(MCPMonitorSnapshot.self, from: Data(#"{"available":true,"observed_at":1700000000.0,"recent_operations":[{"operation_id":"op-no-count","operation":"gemini_ask","state":"completed"}]}"#.utf8))
        #expect(abs(unix.observedAt.timeIntervalSince1970 - 1_700_000_000) < 0.01 && unix.recentOperations.first?.artifactCount == 0)

        let frac = try dec.decode(MCPMonitorSnapshot.self, from: Data(#"{"available":true,"observed_at":"2027-01-01T09:15:30.456Z"}"#.utf8))
        #expect(abs(frac.observedAt.timeIntervalSince1970 - 1_798_794_930.456) < 0.01)

        let std = try dec.decode(MCPMonitorSnapshot.self, from: Data(#"{"available":true,"observed_at":"2027-01-01T09:15:30Z"}"#.utf8))
        #expect(abs(std.observedAt.timeIntervalSince1970 - 1_798_794_930.0) < 0.01)
    }
}
