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
        let plistEnv = (operationDBURLs == nil || cleanupDBURLs == nil) ? readLaunchAgentEnvironment() : nil
        let existingOpURLs = resolvedOperationDBURLs(plistEnv: plistEnv).filter { FileManager.default.fileExists(atPath: $0.path) }
        let existingCleanupURLs = resolvedCleanupDBURLs(plistEnv: plistEnv).filter { FileManager.default.fileExists(atPath: $0.path) }
        if existingOpURLs.isEmpty && existingCleanupURLs.isEmpty {
            return MCPMonitorSnapshot(available: false, sourceLabel: "local", observedAt: Date(timeIntervalSince1970: now))
        }

        var opsByID: [String: OpRow] = [:]
        var artifactCounts: [String: Int] = [:], seenArtKeys = Set<String>()
        var latestArt: [String: (order: Double, path: String?, mime: String?)] = [:]
        var cooldowns: [String: MCPMediaCooldown] = [:], slots: [String: MCPMediaSlot] = [:]
        var claims = 0, chats = 0, artifactsTotal = 0

        for url in existingOpURLs {
            readOperationsDB(at: url, now: now) { ops, arts, cds, slts, c, ch in
                for op in ops {
                    let rhs = op.updatedAt ?? op.createdAt ?? -Double.infinity
                    let lhs = opsByID[op.operationId].map { $0.updatedAt ?? $0.createdAt ?? -Double.infinity } ?? -Double.infinity
                    if rhs >= lhs { opsByID[op.operationId] = op }
                }
                for art in arts {
                    if let p = art.localPath, !p.isEmpty, !seenArtKeys.insert("\(art.operationId ?? "")|\(p)").inserted { continue }
                    artifactsTotal += 1
                    guard let opId = art.operationId else { continue }
                    artifactCounts[opId, default: 0] += 1
                    if art.sortOrder >= (latestArt[opId]?.order ?? -Double.infinity) { latestArt[opId] = (art.sortOrder, art.localPath, art.mimeType) }
                }
                for cd in cds where cd.expiresAt >= (cooldowns[cd.mediaType]?.expiresAt ?? -Double.infinity) { cooldowns[cd.mediaType] = cd }
                for s in slts {
                    let key = "\(s.mediaType)-\(s.operationId)"
                    if s.expiresAt >= (slots[key]?.expiresAt ?? -Double.infinity) { slots[key] = s }
                }
                claims += c
                chats += ch
            }
        }

        let cleanupSummary = existingCleanupURLs.reduce(MCPCleanupSummary()) { acc, url in
            let p = readCleanupDB(at: url, now: now)
            return MCPCleanupSummary(pending: acc.pending + p.pending, duePending: acc.duePending + p.duePending, completed: acc.completed + p.completed, retained: acc.retained + p.retained)
        }

        let allOps = Array(opsByID.values)
        var running = 0, partial = 0, completed = 0, failed = 0, cancelled = 0
        var byToolMap: [String: (total: Int, completed: Int, partial: Int, running: Int, failed: Int)] = [:]
        for op in allOps {
            var t = byToolMap[op.operation] ?? (0, 0, 0, 0, 0)
            t.total += 1
            switch op.state.lowercased() {
            case "running", "pending", "queued", "accepted": running += 1; t.running += 1
            case "partial": partial += 1; t.partial += 1
            case "completed", "succeeded", "done": completed += 1; t.completed += 1
            case "failed", "error": failed += 1; t.failed += 1
            case "cancelled", "canceled": cancelled += 1
            default: break
            }
            byToolMap[op.operation] = t
        }

        let byTool = byToolMap.keys.sorted().map { op in
            let e = byToolMap[op]!
            return MCPToolBreakdown(operation: op, total: e.total, completed: e.completed, partial: e.partial, running: e.running, failed: e.failed)
        }
        let recentOps = allOps.sorted {
            let l = $0.updatedAt ?? $0.createdAt ?? -Double.infinity, r = $1.updatedAt ?? $1.createdAt ?? -Double.infinity
            return l != r ? l > r : $0.operationId > $1.operationId
        }.prefix(clampedLimit).map { op in
            let art = latestArt[op.operationId]
            return MCPOperationItem(
                operationId: op.operationId, operation: op.operation, state: op.state, phase: op.phase,
                requestedModel: op.requestedModel, effectiveBackend: op.effectiveBackend, errorCode: op.errorCode,
                artifactState: op.artifactState, createdAt: op.createdAt, updatedAt: op.updatedAt,
                artifactPath: art?.path, artifactMime: art?.mime, artifactCount: artifactCounts[op.operationId] ?? 0
            )
        }

        return MCPMonitorSnapshot(
            available: true, sourceLabel: "local",
            operationsSummary: MCPOperationsSummary(total: allOps.count, running: running, partial: partial, completed: completed, failed: failed, cancelled: cancelled),
            byTool: byTool, recentOperations: recentOps,
            activeCooldowns: cooldowns.values.sorted { $0.mediaType < $1.mediaType },
            activeSlots: slots.values.sorted { $0.expiresAt < $1.expiresAt },
            cleanupQueue: cleanupSummary, webApprovalClaims: claims,
            macAttachedTaskChats: chats, artifactsTotal: artifactsTotal,
            observedAt: Date(timeIntervalSince1970: now)
        )
    }

    private struct OpRow {
        let operationId, operation, state: String
        let phase, requestedModel, effectiveBackend, errorCode, artifactState: String?
        let createdAt, updatedAt: Double?
    }
    private struct ArtRow {
        let operationId, localPath, mimeType: String?
        let sortOrder: Double
    }

    func resolvedOperationDBURLs(plistEnv: [String: String]? = nil) -> [URL] {
        resolveDBURLs(override: operationDBURLs, envKey: "GEMINI_OPERATION_DB_PATH", filename: "operations.sqlite3", plistEnv: plistEnv)
    }

    func resolvedCleanupDBURLs(plistEnv: [String: String]? = nil) -> [URL] {
        resolveDBURLs(override: cleanupDBURLs, envKey: "GEMINI_CLEANUP_DB_PATH", filename: "cleanup.sqlite3", plistEnv: plistEnv)
    }

    private func resolveDBURLs(override: [URL]?, envKey: String, filename: String, plistEnv: [String: String]?) -> [URL] {
        var urls: [URL] = override ?? []
        if override == nil {
            let env = plistEnv ?? readLaunchAgentEnvironment()
            if let raw = env[envKey], !raw.isEmpty {
                let expanded = raw == "~" ? homeDirectory.path : (raw.hasPrefix("~/") ? homeDirectory.appendingPathComponent(String(raw.dropFirst(2))).path : raw)
                urls.append(URL(fileURLWithPath: expanded))
            }
            urls.append(homeDirectory.appendingPathComponent(".local/state/gemini-web-mcp/\(filename)"))
            urls.append(homeDirectory.appendingPathComponent(".local/state/gemini-web-mcp/dsh/\(filename)"))
        }
        var seen = Set<String>()
        return urls.compactMap { let std = $0.standardizedFileURL.path; return seen.insert(std).inserted ? URL(fileURLWithPath: std) : nil }
    }

    private func readLaunchAgentEnvironment() -> [String: String] {
        let plistURL = homeDirectory.appendingPathComponent("Library/LaunchAgents/com.gemini-web-mcp.gateway.plist")
        guard let data = try? Data(contentsOf: plistURL),
              let dict = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              let env = dict["EnvironmentVariables"] as? [String: Any] else { return [:] }
        return env.compactMapValues { $0 as? String }
    }

    private func openReadOnly(url: URL) -> OpaquePointer? {
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        var db: OpaquePointer?
        if sqlite3_open_v2(url.path, &db, SQLITE_OPEN_READWRITE | SQLITE_OPEN_NOMUTEX, nil) == SQLITE_OK, let opened = db {
            _ = sqlite3_exec(opened, "PRAGMA query_only = ON;", nil, nil, nil)
            sqlite3_busy_timeout(opened, 1500)
            return opened
        }
        if let opened = db { sqlite3_close_v2(opened); db = nil }
        var allowed = CharacterSet.urlPathAllowed
        allowed.remove(charactersIn: "?#")
        let uri = "file:\(url.path.addingPercentEncoding(withAllowedCharacters: allowed) ?? url.path)?mode=ro&immutable=1"
        guard sqlite3_open_v2(uri, &db, SQLITE_OPEN_READONLY | SQLITE_OPEN_URI | SQLITE_OPEN_NOMUTEX, nil) == SQLITE_OK, let opened = db else {
            if let db { sqlite3_close_v2(db) }
            return nil
        }
        sqlite3_busy_timeout(opened, 1500)
        return opened
    }

    private func queryRows(db: OpaquePointer, sql: String, bind: ((OpaquePointer?) -> Void)? = nil, row: (OpaquePointer?) -> Void) {
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return }
        defer { sqlite3_finalize(stmt) }
        bind?(stmt)
        while sqlite3_step(stmt) == SQLITE_ROW { row(stmt) }
    }

    private func tableExists(db: OpaquePointer, name: String) -> Bool {
        var found = false
        queryRows(db: db, sql: "SELECT 1 FROM sqlite_master WHERE type='table' AND name=? LIMIT 1", bind: {
            sqlite3_bind_text($0, 1, name, -1, Self.sqliteTransient)
        }) { _ in found = true }
        return found
    }

    private func tableColumns(db: OpaquePointer, name: String) -> Set<String> {
        var cols = Set<String>()
        queryRows(db: db, sql: "PRAGMA table_info(\"\(name.replacingOccurrences(of: "\"", with: "\"\""))\")") { stmt in
            if let colName = columnText(stmt, 1) { cols.insert(colName.lowercased()) }
        }
        return cols
    }

    private func readOperationsDB(at url: URL, now: TimeInterval, consume: ([OpRow], [ArtRow], [MCPMediaCooldown], [MCPMediaSlot], Int, Int) -> Void) {
        guard let db = openReadOnly(url: url) else { return }
        defer { sqlite3_close_v2(db) }

        var ops: [OpRow] = [], arts: [ArtRow] = [], cds: [MCPMediaCooldown] = [], slts: [MCPMediaSlot] = []
        if tableExists(db: db, name: "operations") {
            let cols = tableColumns(db: db, name: "operations")
            let col: (String) -> String = { cols.contains($0) ? $0 : "NULL" }
            let sql = "SELECT \(col("operation_id")), \(col("operation")), \(col("state")), \(col("phase")), \(col("requested_model")), \(col("effective_backend")), \(col("error_code")), \(col("artifact_state")), \(col("created_at")), \(col("updated_at")) FROM operations"
            queryRows(db: db, sql: sql) { stmt in
                guard let opId = columnText(stmt, 0) else { return }
                ops.append(OpRow(
                    operationId: opId, operation: columnText(stmt, 1) ?? "unknown", state: columnText(stmt, 2) ?? "unknown",
                    phase: columnText(stmt, 3), requestedModel: columnText(stmt, 4), effectiveBackend: columnText(stmt, 5),
                    errorCode: columnText(stmt, 6), artifactState: columnText(stmt, 7),
                    createdAt: columnOptionalDouble(stmt, 8), updatedAt: columnOptionalDouble(stmt, 9)
                ))
            }
        }
        if tableExists(db: db, name: "operation_artifacts") {
            let cols = tableColumns(db: db, name: "operation_artifacts")
            let pathExpr = (cols.contains("local_path") && cols.contains("path")) ? "COALESCE(local_path, path)"
                : (cols.contains("local_path") ? "local_path" : (cols.contains("path") ? "path" : "NULL"))
            let sortParts = (cols.contains("updated_at") ? ["updated_at"] : []) + (cols.contains("created_at") ? ["created_at"] : []) + ["CAST(rowid AS REAL)"]
            let sortExpr = sortParts.count == 1 ? sortParts[0] : "COALESCE(\(sortParts.joined(separator: ", ")))"
            queryRows(db: db, sql: "SELECT \(cols.contains("operation_id") ? "operation_id" : "NULL"), \(pathExpr), \(cols.contains("mime_type") ? "mime_type" : "NULL"), \(sortExpr) FROM operation_artifacts") { stmt in
                arts.append(ArtRow(operationId: columnText(stmt, 0), localPath: columnText(stmt, 1), mimeType: columnText(stmt, 2), sortOrder: sqlite3_column_double(stmt, 3)))
            }
        }
        if tableExists(db: db, name: "media_quota_cooldowns") {
            queryRows(db: db, sql: "SELECT media_type, expires_at FROM media_quota_cooldowns WHERE expires_at > ?", bind: { sqlite3_bind_double($0, 1, now) }) { stmt in
                guard let mt = columnText(stmt, 0) else { return }
                let exp = sqlite3_column_double(stmt, 1)
                cds.append(MCPMediaCooldown(mediaType: mt, expiresAt: exp, remainingSeconds: max(0, Int((exp - now).rounded(.down)))))
            }
        }
        if tableExists(db: db, name: "media_concurrency_slots") {
            queryRows(db: db, sql: "SELECT media_type, operation_id, expires_at FROM media_concurrency_slots WHERE expires_at > ?", bind: { sqlite3_bind_double($0, 1, now) }) { stmt in
                guard let mt = columnText(stmt, 0), let opId = columnText(stmt, 1) else { return }
                slts.append(MCPMediaSlot(mediaType: mt, operationId: opId, expiresAt: sqlite3_column_double(stmt, 2)))
            }
        }
        let count: (String) -> Int = { tbl in
            guard tableExists(db: db, name: tbl) else { return 0 }
            var c = 0
            queryRows(db: db, sql: "SELECT COUNT(*) FROM \(tbl)") { c = Int(sqlite3_column_int64($0, 0)) }
            return c
        }
        consume(ops, arts, cds, slts, count("web_task_approval_claims"), count("mac_attached_task_chats"))
    }

    private func readCleanupDB(at url: URL, now: TimeInterval) -> MCPCleanupSummary {
        guard let db = openReadOnly(url: url) else { return MCPCleanupSummary() }
        defer { sqlite3_close_v2(db) }
        guard tableExists(db: db, name: "cleanup") else { return MCPCleanupSummary() }
        var summary = MCPCleanupSummary()
        let sql = "SELECT COALESCE(SUM(CASE WHEN state='pending' THEN 1 ELSE 0 END),0), COALESCE(SUM(CASE WHEN state='pending' AND delete_at<=? THEN 1 ELSE 0 END),0), COALESCE(SUM(CASE WHEN state='completed' THEN 1 ELSE 0 END),0), COALESCE(SUM(CASE WHEN state='retained' THEN 1 ELSE 0 END),0) FROM cleanup"
        queryRows(db: db, sql: sql, bind: { sqlite3_bind_double($0, 1, now) }) { stmt in
            summary = MCPCleanupSummary(
                pending: Int(sqlite3_column_int64(stmt, 0)), duePending: Int(sqlite3_column_int64(stmt, 1)),
                completed: Int(sqlite3_column_int64(stmt, 2)), retained: Int(sqlite3_column_int64(stmt, 3))
            )
        }
        return summary
    }

    private func columnText(_ stmt: OpaquePointer?, _ idx: Int32) -> String? {
        guard sqlite3_column_type(stmt, idx) != SQLITE_NULL, let ptr = sqlite3_column_text(stmt, idx) else { return nil }
        return String(decoding: Data(bytes: ptr, count: max(0, Int(sqlite3_column_bytes(stmt, idx)))), as: UTF8.self)
    }

    private func columnOptionalDouble(_ stmt: OpaquePointer?, _ idx: Int32) -> Double? {
        sqlite3_column_type(stmt, idx) == SQLITE_NULL ? nil : sqlite3_column_double(stmt, idx)
    }
}
