import Foundation

public struct MCPOperationsSummary: Sendable, Codable, Equatable {
    public let total, running, partial, completed, failed, cancelled: Int

    public init(total: Int = 0, running: Int = 0, partial: Int = 0, completed: Int = 0, failed: Int = 0, cancelled: Int = 0) {
        self.total = total; self.running = running; self.partial = partial
        self.completed = completed; self.failed = failed; self.cancelled = cancelled
    }
}

public struct MCPToolBreakdown: Sendable, Codable, Equatable, Identifiable {
    public var id: String { operation }
    public let operation: String
    public let total, completed, partial, running, failed: Int

    public init(operation: String, total: Int = 0, completed: Int = 0, partial: Int = 0, running: Int = 0, failed: Int = 0) {
        self.operation = operation; self.total = total; self.completed = completed
        self.partial = partial; self.running = running; self.failed = failed
    }
}

public struct MCPOperationItem: Sendable, Codable, Equatable, Identifiable {
    public var id: String { operationId }
    public let operationId, operation, state: String
    public let phase, requestedModel, effectiveBackend, errorCode, artifactState, artifactPath, artifactMime: String?
    public let createdAt, updatedAt: Double?
    public let artifactCount: Int

    enum CodingKeys: String, CodingKey {
        case operation, state, phase
        case operationId = "operation_id", requestedModel = "requested_model", effectiveBackend = "effective_backend"
        case errorCode = "error_code", artifactState = "artifact_state", createdAt = "created_at", updatedAt = "updated_at"
        case artifactPath = "artifact_path", artifactMime = "artifact_mime", artifactCount = "artifact_count"
    }

    public init(
        operationId: String, operation: String, state: String, phase: String? = nil, requestedModel: String? = nil,
        effectiveBackend: String? = nil, errorCode: String? = nil, artifactState: String? = nil,
        createdAt: Double? = nil, updatedAt: Double? = nil, artifactPath: String? = nil, artifactMime: String? = nil,
        artifactCount: Int = 0
    ) {
        self.operationId = operationId; self.operation = operation; self.state = state; self.phase = phase
        self.requestedModel = requestedModel; self.effectiveBackend = effectiveBackend; self.errorCode = errorCode
        self.artifactState = artifactState; self.createdAt = createdAt; self.updatedAt = updatedAt
        self.artifactPath = artifactPath; self.artifactMime = artifactMime; self.artifactCount = artifactCount
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        operationId = try c.decode(String.self, forKey: .operationId)
        operation = try c.decodeIfPresent(String.self, forKey: .operation) ?? "unknown"
        state = try c.decodeIfPresent(String.self, forKey: .state) ?? "unknown"
        phase = try c.decodeIfPresent(String.self, forKey: .phase)
        requestedModel = try c.decodeIfPresent(String.self, forKey: .requestedModel)
        effectiveBackend = try c.decodeIfPresent(String.self, forKey: .effectiveBackend)
        errorCode = try c.decodeIfPresent(String.self, forKey: .errorCode)
        artifactState = try c.decodeIfPresent(String.self, forKey: .artifactState)
        createdAt = try c.decodeIfPresent(Double.self, forKey: .createdAt)
        updatedAt = try c.decodeIfPresent(Double.self, forKey: .updatedAt)
        artifactPath = try c.decodeIfPresent(String.self, forKey: .artifactPath)
        artifactMime = try c.decodeIfPresent(String.self, forKey: .artifactMime)
        artifactCount = try c.decodeIfPresent(Int.self, forKey: .artifactCount) ?? 0
    }
}

public struct MCPMediaCooldown: Sendable, Codable, Equatable, Identifiable {
    public var id: String { mediaType }
    public let mediaType: String
    public let expiresAt: Double
    public let remainingSeconds: Int

    enum CodingKeys: String, CodingKey {
        case mediaType = "media_type", expiresAt = "expires_at", remainingSeconds = "remaining_seconds"
    }

    public init(mediaType: String, expiresAt: Double, remainingSeconds: Int) {
        self.mediaType = mediaType; self.expiresAt = expiresAt; self.remainingSeconds = remainingSeconds
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        mediaType = try c.decode(String.self, forKey: .mediaType)
        expiresAt = try c.decode(Double.self, forKey: .expiresAt)
        if let v = try? c.decode(Int.self, forKey: .remainingSeconds) { remainingSeconds = v }
        else if let d = try? c.decode(Double.self, forKey: .remainingSeconds) { remainingSeconds = Int(d.rounded()) }
        else { remainingSeconds = 0 }
    }
}

public struct MCPMediaSlot: Sendable, Codable, Equatable, Identifiable {
    public var id: String { "\(mediaType)-\(operationId)" }
    public let mediaType, operationId: String
    public let expiresAt: Double

    enum CodingKeys: String, CodingKey {
        case mediaType = "media_type", operationId = "operation_id", expiresAt = "expires_at"
    }

    public init(mediaType: String, operationId: String, expiresAt: Double) {
        self.mediaType = mediaType; self.operationId = operationId; self.expiresAt = expiresAt
    }
}

public struct MCPCleanupSummary: Sendable, Codable, Equatable {
    public let pending, duePending, completed, retained: Int
    enum CodingKeys: String, CodingKey { case pending, completed, retained; case duePending = "due_pending" }

    public init(pending: Int = 0, duePending: Int = 0, completed: Int = 0, retained: Int = 0) {
        self.pending = pending; self.duePending = duePending; self.completed = completed; self.retained = retained
    }
}

public struct MCPMonitorSnapshot: Sendable, Codable, Equatable {
    public let available: Bool
    public let sourceLabel: String
    public let operationsSummary: MCPOperationsSummary
    public let byTool: [MCPToolBreakdown]
    public let recentOperations: [MCPOperationItem]
    public let activeCooldowns: [MCPMediaCooldown]
    public let activeSlots: [MCPMediaSlot]
    public let cleanupQueue: MCPCleanupSummary
    public let webApprovalClaims, macAttachedTaskChats, artifactsTotal: Int
    public let observedAt: Date

    enum CodingKeys: String, CodingKey {
        case available
        case sourceLabel = "source_label", operationsSummary = "operations_summary", byTool = "by_tool"
        case recentOperations = "recent_operations", activeCooldowns = "active_cooldowns", activeSlots = "active_slots"
        case mediaGuards = "media_guards", cleanupQueue = "cleanup_queue"
        case webApprovalClaims = "web_approval_claims", webApprovalClaimsAlt = "web_task_approval_claims"
        case macAttachedTaskChats = "mac_attached_task_chats", artifactsTotal = "artifacts_total", observedAt = "observed_at"
    }

    private enum MediaGuardsKeys: String, CodingKey {
        case activeCooldowns = "active_cooldowns", activeSlots = "active_slots"
    }

    public init(
        available: Bool, sourceLabel: String, operationsSummary: MCPOperationsSummary = MCPOperationsSummary(),
        byTool: [MCPToolBreakdown] = [], recentOperations: [MCPOperationItem] = [],
        activeCooldowns: [MCPMediaCooldown] = [], activeSlots: [MCPMediaSlot] = [],
        cleanupQueue: MCPCleanupSummary = MCPCleanupSummary(),
        webApprovalClaims: Int = 0, macAttachedTaskChats: Int = 0, artifactsTotal: Int = 0, observedAt: Date = Date()
    ) {
        self.available = available; self.sourceLabel = sourceLabel; self.operationsSummary = operationsSummary
        self.byTool = byTool; self.recentOperations = recentOperations
        self.activeCooldowns = activeCooldowns; self.activeSlots = activeSlots; self.cleanupQueue = cleanupQueue
        self.webApprovalClaims = webApprovalClaims; self.macAttachedTaskChats = macAttachedTaskChats
        self.artifactsTotal = artifactsTotal; self.observedAt = observedAt
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        available = try c.decodeIfPresent(Bool.self, forKey: .available) ?? true
        sourceLabel = try c.decodeIfPresent(String.self, forKey: .sourceLabel) ?? "gateway"
        operationsSummary = try c.decodeIfPresent(MCPOperationsSummary.self, forKey: .operationsSummary) ?? MCPOperationsSummary()
        byTool = try c.decodeIfPresent([MCPToolBreakdown].self, forKey: .byTool) ?? []
        recentOperations = try c.decodeIfPresent([MCPOperationItem].self, forKey: .recentOperations) ?? []
        if let g = try? c.nestedContainer(keyedBy: MediaGuardsKeys.self, forKey: .mediaGuards) {
            activeCooldowns = try g.decodeIfPresent([MCPMediaCooldown].self, forKey: .activeCooldowns) ?? []
            activeSlots = try g.decodeIfPresent([MCPMediaSlot].self, forKey: .activeSlots) ?? []
        } else {
            activeCooldowns = try c.decodeIfPresent([MCPMediaCooldown].self, forKey: .activeCooldowns) ?? []
            activeSlots = try c.decodeIfPresent([MCPMediaSlot].self, forKey: .activeSlots) ?? []
        }
        cleanupQueue = try c.decodeIfPresent(MCPCleanupSummary.self, forKey: .cleanupQueue) ?? MCPCleanupSummary()
        webApprovalClaims = try c.decodeIfPresent(Int.self, forKey: .webApprovalClaims)
            ?? (try? c.decodeIfPresent(Int.self, forKey: .webApprovalClaimsAlt)) ?? 0
        macAttachedTaskChats = try c.decodeIfPresent(Int.self, forKey: .macAttachedTaskChats) ?? 0
        artifactsTotal = try c.decodeIfPresent(Int.self, forKey: .artifactsTotal) ?? 0
        if let epoch = try? c.decodeIfPresent(Double.self, forKey: .observedAt) {
            observedAt = Date(timeIntervalSince1970: epoch)
        } else if let iso = try? c.decodeIfPresent(String.self, forKey: .observedAt), let parsed = Self.parseISO8601Date(iso) {
            observedAt = parsed
        } else {
            observedAt = (try? c.decodeIfPresent(Date.self, forKey: .observedAt)) ?? Date()
        }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(available, forKey: .available); try c.encode(sourceLabel, forKey: .sourceLabel)
        try c.encode(operationsSummary, forKey: .operationsSummary); try c.encode(byTool, forKey: .byTool)
        try c.encode(recentOperations, forKey: .recentOperations); try c.encode(activeCooldowns, forKey: .activeCooldowns)
        try c.encode(activeSlots, forKey: .activeSlots); try c.encode(cleanupQueue, forKey: .cleanupQueue)
        try c.encode(webApprovalClaims, forKey: .webApprovalClaims)
        try c.encode(macAttachedTaskChats, forKey: .macAttachedTaskChats)
        try c.encode(artifactsTotal, forKey: .artifactsTotal); try c.encode(observedAt, forKey: .observedAt)
    }
}
