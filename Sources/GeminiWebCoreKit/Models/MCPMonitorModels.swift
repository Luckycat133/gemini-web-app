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
        case cleanupQueue = "cleanup_queue"
        case webApprovalClaims = "web_approval_claims"
        case macAttachedTaskChats = "mac_attached_task_chats"
        case artifactsTotal = "artifacts_total"
        case observedAt = "observed_at"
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
}
