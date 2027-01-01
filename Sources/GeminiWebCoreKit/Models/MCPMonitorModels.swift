import Foundation

public struct MCPOperationsSummary: Sendable, Codable, Equatable {
    public let total: Int
    public let running: Int
    public let partial: Int
    public let completed: Int
    public let failed: Int
    public let cancelled: Int

    public init(
        total: Int = 0,
        running: Int = 0,
        partial: Int = 0,
        completed: Int = 0,
        failed: Int = 0,
        cancelled: Int = 0
    ) {
        self.total = total
        self.running = running
        self.partial = partial
        self.completed = completed
        self.failed = failed
        self.cancelled = cancelled
    }
}

public struct MCPToolBreakdown: Sendable, Codable, Equatable, Identifiable {
    public var id: String { operation }
    public let operation: String
    public let total: Int
    public let completed: Int
    public let partial: Int
    public let running: Int
    public let failed: Int

    public init(
        operation: String,
        total: Int = 0,
        completed: Int = 0,
        partial: Int = 0,
        running: Int = 0,
        failed: Int = 0
    ) {
        self.operation = operation
        self.total = total
        self.completed = completed
        self.partial = partial
        self.running = running
        self.failed = failed
    }
}

public struct MCPOperationItem: Sendable, Codable, Equatable, Identifiable {
    public var id: String { operationId }
    public let operationId: String
    public let operation: String
    public let state: String
    public let phase: String?
    public let requestedModel: String?
    public let effectiveBackend: String?
    public let errorCode: String?
    public let artifactState: String?
    public let createdAt: Double?
    public let updatedAt: Double?
    public let artifactPath: String?
    public let artifactMime: String?
    public let artifactCount: Int

    enum CodingKeys: String, CodingKey {
        case operationId = "operation_id"
        case operation
        case state
        case phase
        case requestedModel = "requested_model"
        case effectiveBackend = "effective_backend"
        case errorCode = "error_code"
        case artifactState = "artifact_state"
        case createdAt = "created_at"
        case updatedAt = "updated_at"
        case artifactPath = "artifact_path"
        case artifactMime = "artifact_mime"
        case artifactCount = "artifact_count"
    }

    public init(
        operationId: String,
        operation: String,
        state: String,
        phase: String? = nil,
        requestedModel: String? = nil,
        effectiveBackend: String? = nil,
        errorCode: String? = nil,
        artifactState: String? = nil,
        createdAt: Double? = nil,
        updatedAt: Double? = nil,
        artifactPath: String? = nil,
        artifactMime: String? = nil,
        artifactCount: Int = 0
    ) {
        self.operationId = operationId
        self.operation = operation
        self.state = state
        self.phase = phase
        self.requestedModel = requestedModel
        self.effectiveBackend = effectiveBackend
        self.errorCode = errorCode
        self.artifactState = artifactState
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.artifactPath = artifactPath
        self.artifactMime = artifactMime
        self.artifactCount = artifactCount
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        operationId = try container.decode(String.self, forKey: .operationId)
        operation = try container.decodeIfPresent(String.self, forKey: .operation) ?? "unknown"
        state = try container.decodeIfPresent(String.self, forKey: .state) ?? "unknown"
        phase = try container.decodeIfPresent(String.self, forKey: .phase)
        requestedModel = try container.decodeIfPresent(String.self, forKey: .requestedModel)
        effectiveBackend = try container.decodeIfPresent(String.self, forKey: .effectiveBackend)
        errorCode = try container.decodeIfPresent(String.self, forKey: .errorCode)
        artifactState = try container.decodeIfPresent(String.self, forKey: .artifactState)
        createdAt = try container.decodeIfPresent(Double.self, forKey: .createdAt)
        updatedAt = try container.decodeIfPresent(Double.self, forKey: .updatedAt)
        artifactPath = try container.decodeIfPresent(String.self, forKey: .artifactPath)
        artifactMime = try container.decodeIfPresent(String.self, forKey: .artifactMime)
        artifactCount = try container.decodeIfPresent(Int.self, forKey: .artifactCount) ?? 0
    }
}

public struct MCPMediaCooldown: Sendable, Codable, Equatable, Identifiable {
    public var id: String { mediaType }
    public let mediaType: String
    public let expiresAt: Double
    public let remainingSeconds: Int

    enum CodingKeys: String, CodingKey {
        case mediaType = "media_type"
        case expiresAt = "expires_at"
        case remainingSeconds = "remaining_seconds"
    }

    public init(mediaType: String, expiresAt: Double, remainingSeconds: Int) {
        self.mediaType = mediaType
        self.expiresAt = expiresAt
        self.remainingSeconds = remainingSeconds
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        mediaType = try container.decode(String.self, forKey: .mediaType)
        expiresAt = try container.decode(Double.self, forKey: .expiresAt)
        if let intVal = try? container.decode(Int.self, forKey: .remainingSeconds) {
            remainingSeconds = intVal
        } else if let doubleVal = try? container.decode(Double.self, forKey: .remainingSeconds) {
            remainingSeconds = Int(doubleVal.rounded())
        } else {
            remainingSeconds = 0
        }
    }
}

public struct MCPMediaSlot: Sendable, Codable, Equatable, Identifiable {
    public var id: String { "\(mediaType)-\(operationId)" }
    public let mediaType: String
    public let operationId: String
    public let expiresAt: Double

    enum CodingKeys: String, CodingKey {
        case mediaType = "media_type"
        case operationId = "operation_id"
        case expiresAt = "expires_at"
    }

    public init(mediaType: String, operationId: String, expiresAt: Double) {
        self.mediaType = mediaType
        self.operationId = operationId
        self.expiresAt = expiresAt
    }
}

public struct MCPCleanupSummary: Sendable, Codable, Equatable {
    public let pending: Int
    public let duePending: Int
    public let completed: Int
    public let retained: Int

    enum CodingKeys: String, CodingKey {
        case pending
        case duePending = "due_pending"
        case completed
        case retained
    }

    public init(pending: Int = 0, duePending: Int = 0, completed: Int = 0, retained: Int = 0) {
        self.pending = pending
        self.duePending = duePending
        self.completed = completed
        self.retained = retained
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
    public let webApprovalClaims: Int
    public let macAttachedTaskChats: Int
    public let artifactsTotal: Int
    public let observedAt: Date

    enum CodingKeys: String, CodingKey {
        case available
        case sourceLabel = "source_label"
        case operationsSummary = "operations_summary"
        case byTool = "by_tool"
        case recentOperations = "recent_operations"
        case activeCooldowns = "active_cooldowns"
        case activeSlots = "active_slots"
        case mediaGuards = "media_guards"
        case cleanupQueue = "cleanup_queue"
        case webApprovalClaims = "web_approval_claims"
        case webApprovalClaimsAlt = "web_task_approval_claims"
        case macAttachedTaskChats = "mac_attached_task_chats"
        case artifactsTotal = "artifacts_total"
        case observedAt = "observed_at"
    }

    private enum MediaGuardsKeys: String, CodingKey {
        case activeCooldowns = "active_cooldowns"
        case activeSlots = "active_slots"
    }

    public init(
        available: Bool,
        sourceLabel: String,
        operationsSummary: MCPOperationsSummary = MCPOperationsSummary(),
        byTool: [MCPToolBreakdown] = [],
        recentOperations: [MCPOperationItem] = [],
        activeCooldowns: [MCPMediaCooldown] = [],
        activeSlots: [MCPMediaSlot] = [],
        cleanupQueue: MCPCleanupSummary = MCPCleanupSummary(),
        webApprovalClaims: Int = 0,
        macAttachedTaskChats: Int = 0,
        artifactsTotal: Int = 0,
        observedAt: Date = Date()
    ) {
        self.available = available
        self.sourceLabel = sourceLabel
        self.operationsSummary = operationsSummary
        self.byTool = byTool
        self.recentOperations = recentOperations
        self.activeCooldowns = activeCooldowns
        self.activeSlots = activeSlots
        self.cleanupQueue = cleanupQueue
        self.webApprovalClaims = webApprovalClaims
        self.macAttachedTaskChats = macAttachedTaskChats
        self.artifactsTotal = artifactsTotal
        self.observedAt = observedAt
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        available = try container.decodeIfPresent(Bool.self, forKey: .available) ?? true
        sourceLabel = try container.decodeIfPresent(String.self, forKey: .sourceLabel) ?? "gateway"
        operationsSummary = try container.decodeIfPresent(MCPOperationsSummary.self, forKey: .operationsSummary) ?? MCPOperationsSummary()
        byTool = try container.decodeIfPresent([MCPToolBreakdown].self, forKey: .byTool) ?? []
        recentOperations = try container.decodeIfPresent([MCPOperationItem].self, forKey: .recentOperations) ?? []

        if let guardsContainer = try? container.nestedContainer(keyedBy: MediaGuardsKeys.self, forKey: .mediaGuards) {
            activeCooldowns = try guardsContainer.decodeIfPresent([MCPMediaCooldown].self, forKey: .activeCooldowns) ?? []
            activeSlots = try guardsContainer.decodeIfPresent([MCPMediaSlot].self, forKey: .activeSlots) ?? []
        } else {
            activeCooldowns = try container.decodeIfPresent([MCPMediaCooldown].self, forKey: .activeCooldowns) ?? []
            activeSlots = try container.decodeIfPresent([MCPMediaSlot].self, forKey: .activeSlots) ?? []
        }

        cleanupQueue = try container.decodeIfPresent(MCPCleanupSummary.self, forKey: .cleanupQueue) ?? MCPCleanupSummary()
        webApprovalClaims = try container.decodeIfPresent(Int.self, forKey: .webApprovalClaims)
            ?? (try? container.decodeIfPresent(Int.self, forKey: .webApprovalClaimsAlt))
            ?? 0
        macAttachedTaskChats = try container.decodeIfPresent(Int.self, forKey: .macAttachedTaskChats) ?? 0
        artifactsTotal = try container.decodeIfPresent(Int.self, forKey: .artifactsTotal) ?? 0
        if let epoch = try? container.decodeIfPresent(Double.self, forKey: .observedAt) {
            observedAt = Date(timeIntervalSince1970: epoch)
        } else if let iso = try? container.decodeIfPresent(String.self, forKey: .observedAt),
                  let parsed = Self.parseISO8601Date(iso) {
            observedAt = parsed
        } else {
            observedAt = (try? container.decodeIfPresent(Date.self, forKey: .observedAt)) ?? Date()
        }
    }

    private static func parseISO8601Date(_ value: String) -> Date? {
        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let parsed = fractional.date(from: value) {
            return parsed
        }
        let standard = ISO8601DateFormatter()
        standard.formatOptions = [.withInternetDateTime]
        return standard.date(from: value)
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(available, forKey: .available)
        try container.encode(sourceLabel, forKey: .sourceLabel)
        try container.encode(operationsSummary, forKey: .operationsSummary)
        try container.encode(byTool, forKey: .byTool)
        try container.encode(recentOperations, forKey: .recentOperations)
        try container.encode(activeCooldowns, forKey: .activeCooldowns)
        try container.encode(activeSlots, forKey: .activeSlots)
        try container.encode(cleanupQueue, forKey: .cleanupQueue)
        try container.encode(webApprovalClaims, forKey: .webApprovalClaims)
        try container.encode(macAttachedTaskChats, forKey: .macAttachedTaskChats)
        try container.encode(artifactsTotal, forKey: .artifactsTotal)
        try container.encode(observedAt, forKey: .observedAt)
    }
}
