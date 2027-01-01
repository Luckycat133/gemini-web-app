import Foundation
import SQLite3

extension MCPMonitorService {
    func openReadOnly(url: URL) -> OpaquePointer? {
        guard FileManager.default.fileExists(atPath: url.path) else {
            return nil
        }

        var db: OpaquePointer?
        let rwFlags = SQLITE_OPEN_READWRITE | SQLITE_OPEN_NOMUTEX
        if sqlite3_open_v2(url.path, &db, rwFlags, nil) == SQLITE_OK, let opened = db {
            _ = sqlite3_exec(opened, "PRAGMA query_only = ON;", nil, nil, nil)
            sqlite3_busy_timeout(opened, 1500)
            return opened
        }
        if let opened = db {
            sqlite3_close_v2(opened)
            db = nil
        }

        let escapedPath = escapeSQLiteURIPath(url.path)
        let uri = "file:\(escapedPath)?mode=ro&immutable=1"
        let roFlags = SQLITE_OPEN_READONLY | SQLITE_OPEN_URI | SQLITE_OPEN_NOMUTEX
        guard sqlite3_open_v2(uri, &db, roFlags, nil) == SQLITE_OK, let opened = db else {
            if let db { sqlite3_close_v2(db) }
            return nil
        }
        sqlite3_busy_timeout(opened, 1500)
        return opened
    }

    private func escapeSQLiteURIPath(_ path: String) -> String {
        var allowed = CharacterSet.urlPathAllowed
        allowed.remove(charactersIn: "?#")
        return path.addingPercentEncoding(withAllowedCharacters: allowed) ?? path
    }

    func tableExists(db: OpaquePointer, name: String) -> Bool {
        let sql = "SELECT 1 FROM sqlite_master WHERE type='table' AND name=? LIMIT 1"
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return false }
        defer { sqlite3_finalize(stmt) }
        sqlite3_bind_text(stmt, 1, name, -1, Self.sqliteTransient)
        return sqlite3_step(stmt) == SQLITE_ROW
    }

    func tableColumns(db: OpaquePointer, name: String) -> Set<String> {
        let escaped = name.replacingOccurrences(of: "\"", with: "\"\"")
        let sql = "PRAGMA table_info(\"\(escaped)\")"
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return [] }
        defer { sqlite3_finalize(stmt) }
        var cols = Set<String>()
        while sqlite3_step(stmt) == SQLITE_ROW {
            if let colName = columnText(stmt, 1) {
                cols.insert(colName.lowercased())
            }
        }
        return cols
    }

    func readOperationsDB(
        at url: URL,
        now: TimeInterval,
        consume: (OperationsDBPayload) -> Void
    ) {
        guard let db = openReadOnly(url: url) else { return }
        defer { sqlite3_close_v2(db) }

        var ops: [OperationRecord] = []
        if tableExists(db: db, name: "operations") {
            let opCols = tableColumns(db: db, name: "operations")
            let colExpr: (String) -> String = { name in
                opCols.contains(name) ? name : "NULL"
            }
            let sql = """
            SELECT \(colExpr("operation_id")), \(colExpr("operation")), \(colExpr("state")),
                   \(colExpr("phase")), \(colExpr("requested_model")), \(colExpr("effective_backend")),
                   \(colExpr("error_code")), \(colExpr("artifact_state")),
                   \(colExpr("created_at")), \(colExpr("updated_at"))
            FROM operations
            """
            var stmt: OpaquePointer?
            if sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK {
                defer { sqlite3_finalize(stmt) }
                while sqlite3_step(stmt) == SQLITE_ROW {
                    guard let opId = columnText(stmt, 0) else { continue }
                    let operation = columnText(stmt, 1) ?? "unknown"
                    let state = columnText(stmt, 2) ?? "unknown"
                    ops.append(OperationRecord(
                        operationId: opId,
                        operation: operation,
                        state: state,
                        phase: columnText(stmt, 3),
                        requestedModel: columnText(stmt, 4),
                        effectiveBackend: columnText(stmt, 5),
                        errorCode: columnText(stmt, 6),
                        artifactState: columnText(stmt, 7),
                        createdAt: columnOptionalDouble(stmt, 8),
                        updatedAt: columnOptionalDouble(stmt, 9)
                    ))
                }
            }
        }

        var artifacts: [ArtifactRecord] = []
        if tableExists(db: db, name: "operation_artifacts") {
            let artCols = tableColumns(db: db, name: "operation_artifacts")
            let opIdExpr = artCols.contains("operation_id") ? "operation_id" : "NULL"
            let pathExpr: String = {
                if artCols.contains("local_path") && artCols.contains("path") {
                    return "COALESCE(local_path, path)"
                }
                if artCols.contains("local_path") { return "local_path" }
                if artCols.contains("path") { return "path" }
                return "NULL"
            }()
            let mimeExpr = artCols.contains("mime_type") ? "mime_type" : "NULL"
            let sortExpr: String = {
                var parts: [String] = []
                if artCols.contains("updated_at") { parts.append("updated_at") }
                if artCols.contains("created_at") { parts.append("created_at") }
                parts.append("CAST(rowid AS REAL)")
                return parts.count == 1 ? parts[0] : "COALESCE(\(parts.joined(separator: ", ")))"
            }()
            let sql = "SELECT \(opIdExpr), \(pathExpr), \(mimeExpr), \(sortExpr) FROM operation_artifacts"
            var stmt: OpaquePointer?
            if sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK {
                defer { sqlite3_finalize(stmt) }
                while sqlite3_step(stmt) == SQLITE_ROW {
                    artifacts.append(ArtifactRecord(
                        operationId: columnText(stmt, 0),
                        localPath: columnText(stmt, 1),
                        mimeType: columnText(stmt, 2),
                        sortOrder: sqlite3_column_double(stmt, 3)
                    ))
                }
            }
        }

        var cooldowns: [MCPMediaCooldown] = []
        if tableExists(db: db, name: "media_quota_cooldowns") {
            let sql = "SELECT media_type, expires_at FROM media_quota_cooldowns WHERE expires_at > ?"
            var stmt: OpaquePointer?
            if sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK {
                defer { sqlite3_finalize(stmt) }
                sqlite3_bind_double(stmt, 1, now)
                while sqlite3_step(stmt) == SQLITE_ROW {
                    guard let mediaType = columnText(stmt, 0) else { continue }
                    let expiresAt = sqlite3_column_double(stmt, 1)
                    let remaining = max(0, Int((expiresAt - now).rounded(.down)))
                    cooldowns.append(MCPMediaCooldown(
                        mediaType: mediaType,
                        expiresAt: expiresAt,
                        remainingSeconds: remaining
                    ))
                }
            }
        }

        var slots: [MCPMediaSlot] = []
        if tableExists(db: db, name: "media_concurrency_slots") {
            let sql = "SELECT media_type, operation_id, expires_at FROM media_concurrency_slots WHERE expires_at > ?"
            var stmt: OpaquePointer?
            if sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK {
                defer { sqlite3_finalize(stmt) }
                sqlite3_bind_double(stmt, 1, now)
                while sqlite3_step(stmt) == SQLITE_ROW {
                    guard let mediaType = columnText(stmt, 0), let opId = columnText(stmt, 1) else { continue }
                    let expiresAt = sqlite3_column_double(stmt, 2)
                    slots.append(MCPMediaSlot(mediaType: mediaType, operationId: opId, expiresAt: expiresAt))
                }
            }
        }

        let claims = tableExists(db: db, name: "web_task_approval_claims")
            ? countRows(db: db, table: "web_task_approval_claims")
            : 0
        let chats = tableExists(db: db, name: "mac_attached_task_chats")
            ? countRows(db: db, table: "mac_attached_task_chats")
            : 0

        consume(OperationsDBPayload(
            operations: ops,
            artifacts: artifacts,
            cooldowns: cooldowns,
            slots: slots,
            webApprovalClaims: claims,
            macAttachedTaskChats: chats
        ))
    }

    func readCleanupDB(at url: URL, now: TimeInterval) -> MCPCleanupSummary {
        guard let db = openReadOnly(url: url) else { return MCPCleanupSummary() }
        defer { sqlite3_close_v2(db) }
        guard tableExists(db: db, name: "cleanup") else { return MCPCleanupSummary() }

        let sql = """
        SELECT
            COALESCE(SUM(CASE WHEN state = 'pending' THEN 1 ELSE 0 END), 0),
            COALESCE(SUM(CASE WHEN state = 'pending' AND delete_at <= ? THEN 1 ELSE 0 END), 0),
            COALESCE(SUM(CASE WHEN state = 'completed' THEN 1 ELSE 0 END), 0),
            COALESCE(SUM(CASE WHEN state = 'retained' THEN 1 ELSE 0 END), 0)
        FROM cleanup
        """
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return MCPCleanupSummary() }
        defer { sqlite3_finalize(stmt) }
        sqlite3_bind_double(stmt, 1, now)
        guard sqlite3_step(stmt) == SQLITE_ROW else { return MCPCleanupSummary() }
        return MCPCleanupSummary(
            pending: Int(sqlite3_column_int64(stmt, 0)),
            duePending: Int(sqlite3_column_int64(stmt, 1)),
            completed: Int(sqlite3_column_int64(stmt, 2)),
            retained: Int(sqlite3_column_int64(stmt, 3))
        )
    }

    private func countRows(db: OpaquePointer, table: String) -> Int {
        let sql = "SELECT COUNT(*) FROM \(table)"
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return 0 }
        defer { sqlite3_finalize(stmt) }
        guard sqlite3_step(stmt) == SQLITE_ROW else { return 0 }
        return Int(sqlite3_column_int64(stmt, 0))
    }

    private func columnText(_ stmt: OpaquePointer?, _ idx: Int32) -> String? {
        guard sqlite3_column_type(stmt, idx) != SQLITE_NULL,
              let ptr = sqlite3_column_text(stmt, idx) else {
            return nil
        }
        let byteCount = max(0, Int(sqlite3_column_bytes(stmt, idx)))
        let data = Data(bytes: ptr, count: byteCount)
        return String(decoding: data, as: UTF8.self)
    }

    private func columnOptionalDouble(_ stmt: OpaquePointer?, _ idx: Int32) -> Double? {
        guard sqlite3_column_type(stmt, idx) != SQLITE_NULL else { return nil }
        return sqlite3_column_double(stmt, idx)
    }
}
