import Foundation

public struct ConcurrencySnapshot: Codable, Sendable, Equatable {
    public let max: Int
    public let active: Int
    public let queued: Int
    public let maxQueue: Int?
    public let rejected: Int

    enum CodingKeys: String, CodingKey {
        case max, active, queued, rejected
        case maxQueue = "max_queue"
    }

    public init(max: Int, active: Int, queued: Int, maxQueue: Int?, rejected: Int) {
        self.max = max
        self.active = active
        self.queued = queued
        self.maxQueue = maxQueue
        self.rejected = rejected
    }
}

public struct WebTaskApprovalRecord: Codable, Sendable, Equatable, Identifiable {
    public let chatId: String
    public let timestamp: Double
    public var id: String { "\(chatId)-\(timestamp)" }

    enum CodingKeys: String, CodingKey {
        case timestamp
        case chatId = "chat_id"
    }
}

public struct WebTaskApprovalsSnapshot: Codable, Sendable, Equatable {
    public let enabled: Bool
    public let watcherRunning: Bool?
    public let preferConversationAllow: Bool
    public let lastScanAt: Double?
    public let activeTasks: Int
    public let approvedTotal: Int
    public let recentApprovals: [WebTaskApprovalRecord]
    public let lastError: String?
    public let lastErrorAt: Double?

    enum CodingKeys: String, CodingKey {
        case enabled
        case watcherRunning = "watcher_running"
        case preferConversationAllow = "prefer_conversation_allow"
        case lastScanAt = "last_scan_at"
        case activeTasks = "active_tasks"
        case approvedTotal = "approved_total"
        case recentApprovals = "recent_approvals"
        case lastError = "last_error"
        case lastErrorAt = "last_error_at"
    }
}

public struct GatewayHealth: Codable, Sendable, Equatable {
    public let status: String
    public let service: String
    public let version: String
    public let clientInitialized: Bool
    public let authStatus: String
    public let authReason: String?
    public let webTaskApprovalsEnabled: Bool
    public let taskApprovalWatcherRunning: Bool
    public let taskPreferConversationAllow: Bool
    public let webTaskApprovals: WebTaskApprovalsSnapshot?
    public let macAppApproverVersion: String?
    public let macAppApprovalsEnabled: Bool
    public let macAppAxBackend: String?
    public let chatOnly: Bool
    public let automaticTransportFallback: Bool
    public let temporaryChat: Bool
    public let processSessionModels: [String]
    public let processSessionMaxPromptBytes: Int
    public let processSessionCooldowns: [String: Int]
    public let authRequired: Bool
    public let promptCacheTTLSeconds: Int
    public let stickySessions: Int
    public let stickyChats: Int
    public let stickyHits: Int
    public let stickyMisses: Int
    public let concurrency: ConcurrencySnapshot
    public let degradedReasons: [String]?
    public let oldestRunningMs: Int?
    public let oldestQueuedMs: Int?
    public let accountTier: String?

    public var isDegraded: Bool {
        status.lowercased() != "ok" || !(degradedReasons?.isEmpty ?? true)
    }

    enum CodingKeys: String, CodingKey {
        case status, service, version, concurrency
        case clientInitialized = "client_initialized"
        case authStatus = "auth_status"
        case authReason = "auth_reason"
        case webTaskApprovalsEnabled = "web_task_approvals_enabled"
        case taskApprovalWatcherRunning = "task_approval_watcher_running"
        case taskPreferConversationAllow = "task_prefer_conversation_allow"
        case webTaskApprovals = "web_task_approvals"
        case macAppApproverVersion = "mac_app_approver_version"
        case macAppApprovalsEnabled = "mac_app_approvals_enabled"
        case macAppAxBackend = "mac_app_ax_backend"
        case chatOnly = "chat_only"
        case automaticTransportFallback = "automatic_transport_fallback"
        case temporaryChat = "temporary_chat"
        case processSessionModels = "process_session_models"
        case processSessionMaxPromptBytes = "process_session_max_prompt_bytes"
        case processSessionCooldowns = "process_session_cooldowns"
        case authRequired = "auth_required"
        case promptCacheTTLSeconds = "prompt_cache_ttl_seconds"
        case stickySessions = "sticky_sessions"
        case stickyChats = "sticky_chats"
        case stickyHits = "sticky_hits"
        case stickyMisses = "sticky_misses"
        case degradedReasons = "degraded_reasons"
        case oldestRunningMs = "oldest_running_ms"
        case oldestQueuedMs = "oldest_queued_ms"
        case accountTier = "account_tier"
    }
}

public struct QueueItem: Codable, Sendable, Equatable, Identifiable {
    public let id: String
    public let endpoint: String
    public let model: String
    public let thinkingLevel: String
    public let state: String
    public let enqueuedAt: Double
    public let startedAt: Double?
    public let waitMs: Int
    public let elapsedMs: Int

    enum CodingKeys: String, CodingKey {
        case id, endpoint, model, state
        case thinkingLevel = "thinking_level"
        case enqueuedAt = "enqueued_at"
        case startedAt = "started_at"
        case waitMs = "wait_ms"
        case elapsedMs = "elapsed_ms"
    }
}

public struct GatewayQueueSnapshot: Codable, Sendable, Equatable {
    public let concurrency: ConcurrencySnapshot
    public let running: [QueueItem]
    public let queued: [QueueItem]
}

public struct GatewayRuntimeConfig: Codable, Sendable, Equatable {
    public var maxConcurrency: Int
    public var maxQueue: Int?
    public var queueTimeoutSeconds: Double
    public let temporaryChat: Bool
    public let promptCacheTTLSeconds: Int
    public let processSessionModels: [String]
    public let processSessionMaxPromptBytes: Int
    public let chatOnly: Bool
    public let webTaskApprovalsEnabled: Bool
    public let taskPreferConversationAllow: Bool?
    public let taskApprovalWatcherRunning: Bool?
    public let macAppApprovalsEnabled: Bool
    public let modelConcurrencyLimits: [String: Int]?

    enum CodingKeys: String, CodingKey {
        case maxConcurrency = "max_concurrency"
        case maxQueue = "max_queue"
        case queueTimeoutSeconds = "queue_timeout_seconds"
        case temporaryChat = "temporary_chat"
        case promptCacheTTLSeconds = "prompt_cache_ttl_seconds"
        case processSessionModels = "process_session_models"
        case processSessionMaxPromptBytes = "process_session_max_prompt_bytes"
        case chatOnly = "chat_only"
        case webTaskApprovalsEnabled = "web_task_approvals_enabled"
        case taskPreferConversationAllow = "task_prefer_conversation_allow"
        case taskApprovalWatcherRunning = "task_approval_watcher_running"
        case macAppApprovalsEnabled = "mac_app_approvals_enabled"
        case modelConcurrencyLimits = "model_concurrency_limits"
    }
}

public struct GatewayConfigPatch: Sendable, Equatable {
    public var maxConcurrency: Int?
    public var maxQueue: Int?
    public var updateMaxQueue: Bool
    public var queueTimeoutSeconds: Double?
    public var webTaskApprovalsEnabled: Bool?
    public var taskPreferConversationAllow: Bool?

    public init(
        maxConcurrency: Int? = nil,
        maxQueue: Int? = nil,
        updateMaxQueue: Bool = false,
        queueTimeoutSeconds: Double? = nil,
        webTaskApprovalsEnabled: Bool? = nil,
        taskPreferConversationAllow: Bool? = nil
    ) {
        self.maxConcurrency = maxConcurrency
        self.maxQueue = maxQueue
        self.updateMaxQueue = updateMaxQueue
        self.queueTimeoutSeconds = queueTimeoutSeconds
        self.webTaskApprovalsEnabled = webTaskApprovalsEnabled
        self.taskPreferConversationAllow = taskPreferConversationAllow
    }

    public func toJSONObject() -> [String: Any] {
        var obj: [String: Any] = [:]
        if let maxConcurrency {
            obj["max_concurrency"] = maxConcurrency
        }
        if updateMaxQueue {
            obj["max_queue"] = maxQueue ?? NSNull()
        }
        if let queueTimeoutSeconds {
            obj["queue_timeout_seconds"] = queueTimeoutSeconds
        }
        if let webTaskApprovalsEnabled {
            obj["web_task_approvals_enabled"] = webTaskApprovalsEnabled
        }
        if let taskPreferConversationAllow {
            obj["task_prefer_conversation_allow"] = taskPreferConversationAllow
        }
        return obj
    }
}
