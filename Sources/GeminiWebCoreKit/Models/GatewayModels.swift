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

public struct UsageCounters: Codable, Sendable, Equatable {
    public let requestsTotal: Int
    public let requestsOK: Int
    public let requestsFailed: Int
    public let stickyHits: Int
    public let stickyMisses: Int
    public let toolCallsTotal: Int
    public let inputTokensEst: Int
    public let outputTokensEst: Int
    public let cachedTokensEst: Int
    public let totalElapsedMs: Int
    public let avgLatencyMs: Int
    public let avgTtftMs: Int?
    public let toolAmnesiaRetries: Int?
    public let cannedRefusalRetries: Int?

    enum CodingKeys: String, CodingKey {
        case requestsTotal = "requests_total"
        case requestsOK = "requests_ok"
        case requestsFailed = "requests_failed"
        case stickyHits = "sticky_hits"
        case stickyMisses = "sticky_misses"
        case toolCallsTotal = "tool_calls_total"
        case inputTokensEst = "input_tokens_est"
        case outputTokensEst = "output_tokens_est"
        case cachedTokensEst = "cached_tokens_est"
        case totalElapsedMs = "total_elapsed_ms"
        case avgLatencyMs = "avg_latency_ms"
        case avgTtftMs = "avg_ttft_ms"
        case toolAmnesiaRetries = "tool_amnesia_retries"
        case cannedRefusalRetries = "canned_refusal_retries"
    }

    public var successRate: Double {
        guard requestsTotal > 0 else { return 1.0 }
        return Double(requestsOK) / Double(requestsTotal)
    }

    public var stickyHitRate: Double {
        let total = stickyHits + stickyMisses
        guard total > 0 else { return 0.0 }
        return Double(stickyHits) / Double(total)
    }
}

public struct StickyStats: Codable, Sendable, Equatable {
    public let sessions: Int
    public let chats: Int
    public let hits: Int
    public let misses: Int
    public let ttlSeconds: Int

    enum CodingKeys: String, CodingKey {
        case sessions, chats, hits, misses
        case ttlSeconds = "ttl_seconds"
    }
}

public struct GatewayStats: Codable, Sendable, Equatable {
    public let startedAt: Double
    public let uptimeSeconds: Int
    public let totals: UsageCounters
    public let byModel: [String: UsageCounters]
    public let version: String
    public let sticky: StickyStats
    public let concurrency: ConcurrencySnapshot
    public let processSessionCooldowns: [String: Int]
    public let webTaskApprovals: WebTaskApprovalsSnapshot?

    enum CodingKeys: String, CodingKey {
        case version, sticky, concurrency, totals
        case startedAt = "started_at"
        case uptimeSeconds = "uptime_seconds"
        case byModel = "by_model"
        case processSessionCooldowns = "process_session_cooldowns"
        case webTaskApprovals = "web_task_approvals"
    }
}

public struct GatewayRequestRecord: Codable, Sendable, Equatable, Identifiable {
    public let id: String
    public let timestamp: Double
    public let endpoint: String
    public let model: String
    public let thinkingLevel: String
    public let transport: String
    public let temporary: Bool
    public let stickyHit: Bool
    public let toolsCount: Int
    public let toolCallsCount: Int
    public let inputTokensEst: Int
    public let outputTokensEst: Int
    public let cachedTokensEst: Int
    public let waitMs: Int
    public let elapsedMs: Int
    public let ttftMs: Int?
    public let status: String
    public let errorType: String?
    public let errorCode: String?
    public let retryCount: Int?
    public let retryReason: String?

    enum CodingKeys: String, CodingKey {
        case id, timestamp, endpoint, model, transport, temporary, status
        case thinkingLevel = "thinking_level"
        case stickyHit = "sticky_hit"
        case toolsCount = "tools_count"
        case toolCallsCount = "tool_calls_count"
        case inputTokensEst = "input_tokens_est"
        case outputTokensEst = "output_tokens_est"
        case cachedTokensEst = "cached_tokens_est"
        case waitMs = "wait_ms"
        case elapsedMs = "elapsed_ms"
        case ttftMs = "ttft_ms"
        case errorType = "error_type"
        case errorCode = "error_code"
        case retryCount = "retry_count"
        case retryReason = "retry_reason"
    }
}

public struct GatewayRequestsResponse: Codable, Sendable, Equatable {
    public let count: Int
    public let requests: [GatewayRequestRecord]
}

public struct QuotaBucket: Sendable, Equatable, Identifiable {
    public let id: String
    public let label: String
    public let remaining: Int?
    public let limit: Int?
    public let resetAt: String?
    public let usagePercentage: Double?

    public init(
        id: String,
        label: String,
        remaining: Int?,
        limit: Int?,
        resetAt: String?,
        usagePercentage: Double? = nil
    ) {
        self.id = id
        self.label = label
        self.remaining = remaining
        self.limit = limit
        self.resetAt = resetAt
        self.usagePercentage = usagePercentage
    }
}

public struct QuotaSummary: Sendable, Equatable {
    public let ok: Bool
    public let tier: String?
    public let abuseStatus: String?
    public let buckets: [QuotaBucket]
    public let error: String?
    public let aiCreditsRemaining: Int?

    public init(
        ok: Bool,
        tier: String?,
        abuseStatus: String?,
        buckets: [QuotaBucket],
        error: String?,
        aiCreditsRemaining: Int? = nil
    ) {
        self.ok = ok
        self.tier = tier
        self.abuseStatus = abuseStatus
        self.buckets = buckets
        self.error = error
        self.aiCreditsRemaining = aiCreditsRemaining
    }
}
