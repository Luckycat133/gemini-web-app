import Foundation
import SQLite3

public struct MCPMonitorService: Sendable {
    private static let sqliteTransient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

    public let homeDirectory: URL
    public let operationDBURLs: [URL]?
    public let cleanupDBURLs: [URL]?

    public init(
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser,
        operationDBURLs: [URL]? = nil,
        cleanupDBURLs: [URL]? = nil
    ) {
        self.homeDirectory = homeDirectory
        self.operationDBURLs = operationDBURLs
        self.cleanupDBURLs = cleanupDBURLs
    }

    public func snapshot(limit: Int = 30, now: TimeInterval = Date().timeIntervalSince1970) -> MCPMonitorSnapshot {
        let clampedLimit = max(1, min(200, limit))
        let opURLs = resolvedOperationDBURLs()
        let cleanupURLs = resolvedCleanupDBURLs()

        let existingOpURLs = opURLs.filter { FileManager.default.fileExists(atPath: $0.path) }
        let existingCleanupURLs = cleanupURLs.filter { FileManager.default.fileExists(atPath: $0.path) }

        if existingOpURLs.isEmpty && existingCleanupURLs.isEmpty {
            return MCPMonitorSnapshot(
                available: false,
                sourceLabel: "local",
                observedAt: Date(timeIntervalSince1970: now)
            )
        }

        var operationsByID: [String: OperationRecord] = [:]
        var artifactCountsByOp: [String: Int] = [:]
        var latestArtifactByOp: [String: (updatedAt: Double, path: String?, mime: String?)] = [:]
        var cooldownsByType: [String: MCPMediaCooldown] = [:]
        var slotsByKey: [String: MCPMediaSlot] = [:]
        var webApprovalClaims = 0
        var macAttachedTaskChats = 0
        var artifactsTotal = 0

        for url in existingOpURLs {
            readOperationsDB(at: url, now: now) {
                ops, artTotal, artCounts, latestArts, cds, sls, claims, chats in
                for op in ops {
                    if let existing = operationsByID[op.operationId] {
                        let lhs = existing.updatedAt ?? existing.createdAt ?? -Double.infinity
                        let rhs = op.updatedAt ?? op.createdAt ?? -Double.infinity
                        if rhs >= lhs {
                            operationsByID[op.operationId] = op
                        }
                    } else {
                        operationsByID[op.operationId] = op
                    }
                }
                artifactsTotal += artTotal
                for (opId, cnt) in artCounts {
                    artifactCountsByOp[opId, default: 0] += cnt
                }
                for (opId, info) in latestArts {
                    if let prev = latestArtifactByOp[opId] {
                        if info.updatedAt >= prev.updatedAt {
                            latestArtifactByOp[opId] = info
                        }
                    } else {
                        latestArtifactByOp[opId] = info
                    }
                }
                for cd in cds {
                    if let prev = cooldownsByType[cd.mediaType] {
                        if cd.expiresAt >= prev.expiresAt {
                            cooldownsByType[cd.mediaType] = cd
                        }
                    } else {
                        cooldownsByType[cd.mediaType] = cd
                    }
                }
                for slot in sls {
                    let key = "\(slot.mediaType)-\(slot.operationId)"
                    if let prev = slotsByKey[key] {
                        if slot.expiresAt >= prev.expiresAt {
                            slotsByKey[key] = slot
                        }
                    } else {
                        slotsByKey[key] = slot
                    }
                }
                webApprovalClaims += claims
                macAttachedTaskChats += chats
            }
        }

        var cleanupSummary = MCPCleanupSummary()
        for url in existingCleanupURLs {
            let part = readCleanupDB(at: url, now: now)
            cleanupSummary = MCPCleanupSummary(
                pending: cleanupSummary.pending + part.pending,
                duePending: cleanupSummary.duePending + part.duePending,
                completed: cleanupSummary.completed + part.completed,
                retained: cleanupSummary.retained + part.retained
            )
        }

        let allOps = Array(operationsByID.values)
        let summary = buildOperationsSummary(from: allOps)
        let byTool = buildToolBreakdowns(from: allOps)
        let recentOps = buildRecentOperations(from: allOps, limit: clampedLimit, artifactCounts: artifactCountsByOp, latestArtifacts: latestArtifactByOp)
        let activeCooldowns = cooldownsByType.values.sorted { $0.mediaType < $1.mediaType }
        let activeSlots = slotsByKey.values.sorted { $0.expiresAt < $1.expiresAt }

        return MCPMonitorSnapshot(
            available: true,
            sourceLabel: "local",
            operationsSummary: summary,
            byTool: byTool,
            recentOperations: recentOps,
            activeCooldowns: activeCooldowns,
            activeSlots: activeSlots,
            cleanupQueue: cleanupSummary,
            webApprovalClaims: webApprovalClaims,
            macAttachedTaskChats: macAttachedTaskChats,
            artifactsTotal: artifactsTotal,
            observedAt: Date(timeIntervalSince1970: now)
        )
    }

    private struct OperationRecord {
        let operationId: String
        let operation: String
        let state: String
        let phase: String?
        let requestedModel: String?
        let effectiveBackend: String?
        let errorCode: String?
        let artifactState: String?
        let createdAt: Double?
        let updatedAt: Double?
    }

    private func resolvedOperationDBURLs() -> [URL] {
        if let operationDBURLs {
            return deduplicateURLs(operationDBURLs)
        }
        let plistEnv = readLaunchAgentEnvironment()
        if let raw = plistEnv["GEMINI_OPERATION_DB_PATH"], !raw.isEmpty {
            let configuredURL = URL(fileURLWithPath: expandTilde(raw))
            if FileManager.default.fileExists(atPath: configuredURL.path) {
                return deduplicateURLs([configuredURL])
            }
        }
        let urls: [URL] = [
            homeDirectory.appendingPathComponent(".local/state/gemini-web-mcp/dsh/operations.sqlite3"),
            homeDirectory.appendingPathComponent(".local/state/gemini-web-mcp/operations.sqlite3"),
        ]
        return deduplicateURLs(urls)
    }

    private func resolvedCleanupDBURLs() -> [URL] {
        if let cleanupDBURLs {
            return deduplicateURLs(cleanupDBURLs)
        }
        let plistEnv = readLaunchAgentEnvironment()
        if let raw = plistEnv["GEMINI_CLEANUP_DB_PATH"], !raw.isEmpty {
            let configuredURL = URL(fileURLWithPath: expandTilde(raw))
            if FileManager.default.fileExists(atPath: configuredURL.path) {
                return deduplicateURLs([configuredURL])
            }
        }
        let urls: [URL] = [
            homeDirectory.appendingPathComponent(".local/state/gemini-web-mcp/dsh/cleanup.sqlite3"),
            homeDirectory.appendingPathComponent(".local/state/gemini-web-mcp/cleanup.sqlite3"),
        ]
        return deduplicateURLs(urls)
    }

    private func expandTilde(_ path: String) -> String {
        if path == "~" { return homeDirectory.path }
        if path.hasPrefix("~/") {
            return homeDirectory.appendingPathComponent(String(path.dropFirst(2))).path
        }
        return path
    }

    private func deduplicateURLs(_ urls: [URL]) -> [URL] {
        var seen = Set<String>()
        var result: [URL] = []
        for url in urls {
            let std = url.standardizedFileURL.path
            if seen.insert(std).inserted {
                result.append(URL(fileURLWithPath: std))
            }
        }
        return result
    }

    private func readLaunchAgentEnvironment() -> [String: String] {
        let plistURL = homeDirectory.appendingPathComponent("Library/LaunchAgents/com.gemini-web-mcp.gateway.plist")
        guard let data = try? Data(contentsOf: plistURL),
              let dict = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              let env = dict["EnvironmentVariables"] as? [String: Any] else {
            return [:]
        }
        var result: [String: String] = [:]
        for (k, v) in env {
            if let s = v as? String {
                result[k] = s
            }
        }
        return result
    }

    private func openReadOnly(url: URL) -> OpaquePointer? {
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

    private func tableExists(db: OpaquePointer, name: String) -> Bool {
        let sql = "SELECT 1 FROM sqlite_master WHERE type='table' AND name=? LIMIT 1"
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return false }
        defer { sqlite3_finalize(stmt) }
        sqlite3_bind_text(stmt, 1, name, -1, Self.sqliteTransient)
        return sqlite3_step(stmt) == SQLITE_ROW
    }

    private func readOperationsDB(
        at url: URL,
        now: TimeInterval,
        consume: (
            [OperationRecord],
            Int,
            [String: Int],
            [String: (updatedAt: Double, path: String?, mime: String?)],
            [MCPMediaCooldown],
            [MCPMediaSlot],
            Int,
            Int
        ) -> Void
    ) {
        guard let db = openReadOnly(url: url) else { return }
        defer { sqlite3_close_v2(db) }

        var ops: [OperationRecord] = []
        if tableExists(db: db, name: "operations") {
            let sql = """
            SELECT operation_id, operation, state, phase, requested_model, effective_backend,
                   error_code, artifact_state, created_at, updated_at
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

        var artifactsTotal = 0
        var artifactCounts: [String: Int] = [:]
        var latestArtifacts: [String: (updatedAt: Double, path: String?, mime: String?)] = [:]
        if tableExists(db: db, name: "operation_artifacts") {
            let sql = """
            SELECT operation_id, local_path, mime_type, COALESCE(updated_at, created_at, 0)
            FROM operation_artifacts
            """
            var stmt: OpaquePointer?
            if sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK {
                defer { sqlite3_finalize(stmt) }
                while sqlite3_step(stmt) == SQLITE_ROW {
                    artifactsTotal += 1
                    guard let opId = columnText(stmt, 0) else { continue }
                    artifactCounts[opId, default: 0] += 1
                    let path = columnText(stmt, 1)
                    let mime = columnText(stmt, 2)
                    let ts = sqlite3_column_double(stmt, 3)
                    if let prev = latestArtifacts[opId] {
                        if ts >= prev.updatedAt {
                            latestArtifacts[opId] = (ts, path, mime)
                        }
                    } else {
                        latestArtifacts[opId] = (ts, path, mime)
                    }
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
                    cooldowns.append(MCPMediaCooldown(mediaType: mediaType, expiresAt: expiresAt, remainingSeconds: remaining))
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

        let claims = tableExists(db: db, name: "web_task_approval_claims") ? countRows(db: db, table: "web_task_approval_claims") : 0
        let chats = tableExists(db: db, name: "mac_attached_task_chats") ? countRows(db: db, table: "mac_attached_task_chats") : 0

        consume(ops, artifactsTotal, artifactCounts, latestArtifacts, cooldowns, slots, claims, chats)
    }

    private func readCleanupDB(at url: URL, now: TimeInterval) -> MCPCleanupSummary {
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

    private func buildOperationsSummary(from ops: [OperationRecord]) -> MCPOperationsSummary {
        var running = 0
        var partial = 0
        var completed = 0
        var failed = 0
        var cancelled = 0
        for op in ops {
            switch op.state.lowercased() {
            case "running", "pending", "queued": running += 1
            case "partial": partial += 1
            case "completed", "succeeded": completed += 1
            case "failed", "error": failed += 1
            case "cancelled", "canceled": cancelled += 1
            default: break
            }
        }
        return MCPOperationsSummary(
            total: ops.count,
            running: running,
            partial: partial,
            completed: completed,
            failed: failed,
            cancelled: cancelled
        )
    }

    private func buildToolBreakdowns(from ops: [OperationRecord]) -> [MCPToolBreakdown] {
        var map: [String: (total: Int, completed: Int, partial: Int, running: Int, failed: Int)] = [:]
        for op in ops {
            var entry = map[op.operation] ?? (0, 0, 0, 0, 0)
            entry.total += 1
            switch op.state.lowercased() {
            case "completed", "succeeded": entry.completed += 1
            case "partial": entry.partial += 1
            case "running", "pending", "queued": entry.running += 1
            case "failed", "error": entry.failed += 1
            default: break
            }
            map[op.operation] = entry
        }
        return map.keys.sorted().map { op in
            let e = map[op]!
            return MCPToolBreakdown(
                operation: op,
                total: e.total,
                completed: e.completed,
                partial: e.partial,
                running: e.running,
                failed: e.failed
            )
        }
    }

    private func buildRecentOperations(
        from ops: [OperationRecord],
        limit: Int,
        artifactCounts: [String: Int],
        latestArtifacts: [String: (updatedAt: Double, path: String?, mime: String?)]
    ) -> [MCPOperationItem] {
        let sorted = ops.sorted {
            let lhs = $0.updatedAt ?? $0.createdAt ?? -Double.infinity
            let rhs = $1.updatedAt ?? $1.createdAt ?? -Double.infinity
            if lhs != rhs { return lhs > rhs }
            return $0.operationId > $1.operationId
        }
        return sorted.prefix(limit).map { op in
            let art = latestArtifacts[op.operationId]
            return MCPOperationItem(
                operationId: op.operationId,
                operation: op.operation,
                state: op.state,
                phase: op.phase,
                requestedModel: op.requestedModel,
                effectiveBackend: op.effectiveBackend,
                errorCode: op.errorCode,
                artifactState: op.artifactState,
                createdAt: op.createdAt,
                updatedAt: op.updatedAt,
                artifactPath: art?.path,
                artifactMime: art?.mime,
                artifactCount: artifactCounts[op.operationId] ?? 0
            )
        }
    }
}
