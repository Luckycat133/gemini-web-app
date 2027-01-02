import Foundation
import SQLite3

public struct MCPMonitorService: Sendable {
    static let sqliteTransient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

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
        let plistEnv: [String: String]? = (operationDBURLs == nil || cleanupDBURLs == nil)
            ? readLaunchAgentEnvironment()
            : nil
        let opURLs = resolvedOperationDBURLs(plistEnv: plistEnv)
        let cleanupURLs = resolvedCleanupDBURLs(plistEnv: plistEnv)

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
        var seenArtifactKeys = Set<String>()
        var latestArtifactByOp: [String: (updatedAt: Double, path: String?, mime: String?)] = [:]
        var cooldownsByType: [String: MCPMediaCooldown] = [:]
        var slotsByKey: [String: MCPMediaSlot] = [:]
        var webApprovalClaims = 0
        var macAttachedTaskChats = 0
        var artifactsTotal = 0

        for url in existingOpURLs {
            readOperationsDB(at: url, now: now) { payload in
                for op in payload.operations {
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
                for art in payload.artifacts {
                    if let path = art.localPath, !path.isEmpty {
                        let dedupKey = "\(art.operationId ?? "")|\(path)"
                        guard seenArtifactKeys.insert(dedupKey).inserted else { continue }
                    }
                    artifactsTotal += 1
                    guard let opId = art.operationId else { continue }
                    artifactCountsByOp[opId, default: 0] += 1
                    let info = (updatedAt: art.sortOrder, path: art.localPath, mime: art.mimeType)
                    if let prev = latestArtifactByOp[opId] {
                        if info.updatedAt >= prev.updatedAt {
                            latestArtifactByOp[opId] = info
                        }
                    } else {
                        latestArtifactByOp[opId] = info
                    }
                }
                for cd in payload.cooldowns {
                    if let prev = cooldownsByType[cd.mediaType] {
                        if cd.expiresAt >= prev.expiresAt {
                            cooldownsByType[cd.mediaType] = cd
                        }
                    } else {
                        cooldownsByType[cd.mediaType] = cd
                    }
                }
                for slot in payload.slots {
                    let key = "\(slot.mediaType)-\(slot.operationId)"
                    if let prev = slotsByKey[key] {
                        if slot.expiresAt >= prev.expiresAt {
                            slotsByKey[key] = slot
                        }
                    } else {
                        slotsByKey[key] = slot
                    }
                }
                webApprovalClaims += payload.webApprovalClaims
                macAttachedTaskChats += payload.macAttachedTaskChats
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
        let recentOps = buildRecentOperations(
            from: allOps,
            limit: clampedLimit,
            artifactCounts: artifactCountsByOp,
            latestArtifacts: latestArtifactByOp
        )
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

    struct OperationRecord {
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

    struct ArtifactRecord {
        let operationId: String?
        let localPath: String?
        let mimeType: String?
        let sortOrder: Double
    }

    struct OperationsDBPayload {
        let operations: [OperationRecord]
        let artifacts: [ArtifactRecord]
        let cooldowns: [MCPMediaCooldown]
        let slots: [MCPMediaSlot]
        let webApprovalClaims: Int
        let macAttachedTaskChats: Int
    }

    func resolvedOperationDBURLs(plistEnv: [String: String]? = nil) -> [URL] {
        if let operationDBURLs {
            return deduplicateURLs(operationDBURLs)
        }
        var urls: [URL] = []
        let env = plistEnv ?? readLaunchAgentEnvironment()
        if let raw = env["GEMINI_OPERATION_DB_PATH"], !raw.isEmpty {
            urls.append(URL(fileURLWithPath: expandTilde(raw)))
        }
        // Prefer state-root ledger first, then legacy dsh/ profile ledger as fallback.
        urls.append(homeDirectory.appendingPathComponent(".local/state/gemini-web-mcp/operations.sqlite3"))
        urls.append(homeDirectory.appendingPathComponent(".local/state/gemini-web-mcp/dsh/operations.sqlite3"))
        return deduplicateURLs(urls)
    }

    func resolvedCleanupDBURLs(plistEnv: [String: String]? = nil) -> [URL] {
        if let cleanupDBURLs {
            return deduplicateURLs(cleanupDBURLs)
        }
        var urls: [URL] = []
        let env = plistEnv ?? readLaunchAgentEnvironment()
        if let raw = env["GEMINI_CLEANUP_DB_PATH"], !raw.isEmpty {
            urls.append(URL(fileURLWithPath: expandTilde(raw)))
        }
        // Prefer state-root cleanup ledger first, then legacy dsh/ profile ledger as fallback.
        urls.append(homeDirectory.appendingPathComponent(".local/state/gemini-web-mcp/cleanup.sqlite3"))
        urls.append(homeDirectory.appendingPathComponent(".local/state/gemini-web-mcp/dsh/cleanup.sqlite3"))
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

    private func buildOperationsSummary(from ops: [OperationRecord]) -> MCPOperationsSummary {
        var running = 0
        var partial = 0
        var completed = 0
        var failed = 0
        var cancelled = 0
        for op in ops {
            switch op.state.lowercased() {
            case "running", "pending", "queued", "accepted": running += 1
            case "partial": partial += 1
            case "completed", "succeeded", "done": completed += 1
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
            case "completed", "succeeded", "done": entry.completed += 1
            case "partial": entry.partial += 1
            case "running", "pending", "queued", "accepted": entry.running += 1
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
