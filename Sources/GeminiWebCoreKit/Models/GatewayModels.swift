import Foundation

public struct ConcurrencySnapshot: Codable, Sendable, Equatable {
    public let max, active, queued, rejected: Int
    public let maxQueue: Int?

    enum CodingKeys: String, CodingKey {
        case max, active, queued, rejected
        case maxQueue = "max_queue"
    }

    public init(max: Int, active: Int, queued: Int, maxQueue: Int?, rejected: Int) {
        self.max = max; self.active = active; self.queued = queued
        self.maxQueue = maxQueue; self.rejected = rejected
    }
}

public struct WebTaskApprovalRecord: Codable, Sendable, Equatable, Identifiable {
    public let chatId: String
    public let timestamp: Double
    public var id: String { "\(chatId)-\(timestamp)" }
    enum CodingKeys: String, CodingKey { case timestamp; case chatId = "chat_id" }
}

public struct WebTaskApprovalsSnapshot: Codable, Sendable, Equatable {
    public let enabled, preferConversationAllow: Bool
    public let watcherRunning: Bool?
    public let lastScanAt, lastErrorAt: Double?
    public let activeTasks, approvedTotal: Int
    public let recentApprovals: [WebTaskApprovalRecord]
    public let lastError: String?

    enum CodingKeys: String, CodingKey {
        case enabled
        case watcherRunning = "watcher_running", preferConversationAllow = "prefer_conversation_allow"
        case lastScanAt = "last_scan_at", activeTasks = "active_tasks", approvedTotal = "approved_total"
        case recentApprovals = "recent_approvals", lastError = "last_error", lastErrorAt = "last_error_at"
    }
}

public struct QuotaReserveSnapshot: Codable, Sendable, Equatable {
    public let enabled, protected: Bool
    public let reservePercent: Double
    public let remainingPercent: Double?
    public let resetAt: String?

    enum CodingKeys: String, CodingKey {
        case enabled, protected
        case reservePercent = "reserve_percent", remainingPercent = "remaining_percent", resetAt = "reset_at"
    }

    public init(enabled: Bool, reservePercent: Double, protected: Bool, remainingPercent: Double? = nil, resetAt: String? = nil) {
        self.enabled = enabled; self.reservePercent = reservePercent; self.protected = protected
        self.remainingPercent = remainingPercent; self.resetAt = resetAt
    }
}

public struct AccountAbuseGuardSnapshot: Codable, Sendable, Equatable {
    public let checked, paused: Bool
    public let isClean: Bool?
    public let statusCode: Int?
    public let signal, pauseReason: String?
    public let pauseRemainingSeconds, upstreamBlockStreak: Int

    public var needsAttention: Bool { paused || isClean == false || upstreamBlockStreak > 0 }

    enum CodingKeys: String, CodingKey {
        case checked, signal, paused
        case isClean = "is_clean", statusCode = "status_code", pauseReason = "pause_reason"
        case pauseRemainingSeconds = "pause_remaining_seconds", upstreamBlockStreak = "upstream_block_streak"
    }

    public init(
        checked: Bool, isClean: Bool? = nil, statusCode: Int? = nil, signal: String? = nil,
        paused: Bool = false, pauseReason: String? = nil, pauseRemainingSeconds: Int = 0, upstreamBlockStreak: Int = 0
    ) {
        self.checked = checked; self.isClean = isClean; self.statusCode = statusCode; self.signal = signal
        self.paused = paused; self.pauseReason = pauseReason
        self.pauseRemainingSeconds = pauseRemainingSeconds; self.upstreamBlockStreak = upstreamBlockStreak
    }
}

public struct GatewayHealth: Codable, Sendable, Equatable {
    public let status, service, version, authStatus: String
    public let clientInitialized, webTaskApprovalsEnabled, taskApprovalWatcherRunning, taskPreferConversationAllow: Bool
    public let macAppApprovalsEnabled, chatOnly, automaticTransportFallback, temporaryChat, authRequired: Bool
    public let authReason, macAppApproverVersion, macAppAxBackend, accountTier: String?
    public let webTaskApprovals: WebTaskApprovalsSnapshot?
    public let processSessionModels: [String]
    public let processSessionMaxPromptBytes, promptCacheTTLSeconds: Int
    public let stickySessions, stickyChats, stickyHits, stickyMisses: Int
    public let processSessionCooldowns: [String: Int]
    public let concurrency: ConcurrencySnapshot
    public let degradedReasons: [String]?
    public let oldestRunningMs, oldestQueuedMs: Int?
    public let quotaReserve: QuotaReserveSnapshot?
    public let accountAbuseGuard: AccountAbuseGuardSnapshot?

    public var isDegraded: Bool {
        status.lowercased() != "ok" || !(degradedReasons?.isEmpty ?? true)
    }

    enum CodingKeys: String, CodingKey {
        case status, service, version, concurrency
        case clientInitialized = "client_initialized", authStatus = "auth_status", authReason = "auth_reason"
        case webTaskApprovalsEnabled = "web_task_approvals_enabled", taskApprovalWatcherRunning = "task_approval_watcher_running"
        case taskPreferConversationAllow = "task_prefer_conversation_allow", webTaskApprovals = "web_task_approvals"
        case macAppApproverVersion = "mac_app_approver_version", macAppApprovalsEnabled = "mac_app_approvals_enabled"
        case macAppAxBackend = "mac_app_ax_backend", chatOnly = "chat_only"
        case automaticTransportFallback = "automatic_transport_fallback", temporaryChat = "temporary_chat"
        case processSessionModels = "process_session_models", processSessionMaxPromptBytes = "process_session_max_prompt_bytes"
        case processSessionCooldowns = "process_session_cooldowns", authRequired = "auth_required"
        case promptCacheTTLSeconds = "prompt_cache_ttl_seconds", stickySessions = "sticky_sessions"
        case stickyChats = "sticky_chats", stickyHits = "sticky_hits", stickyMisses = "sticky_misses"
        case degradedReasons = "degraded_reasons", oldestRunningMs = "oldest_running_ms", oldestQueuedMs = "oldest_queued_ms"
        case accountTier = "account_tier", quotaReserve = "quota_reserve", accountAbuseGuard = "account_abuse_guard"
    }
}

public struct QueueItem: Codable, Sendable, Equatable, Identifiable {
    public let id, endpoint, model, thinkingLevel, state: String
    public let enqueuedAt: Double
    public let startedAt: Double?
    public let waitMs, elapsedMs: Int

    enum CodingKeys: String, CodingKey {
        case id, endpoint, model, state
        case thinkingLevel = "thinking_level", enqueuedAt = "enqueued_at", startedAt = "started_at"
        case waitMs = "wait_ms", elapsedMs = "elapsed_ms"
    }
}

public struct GatewayQueueSnapshot: Codable, Sendable, Equatable {
    public let concurrency: ConcurrencySnapshot
    public let running, queued: [QueueItem]
}

public struct GatewayRuntimeConfig: Codable, Sendable, Equatable {
    public var maxConcurrency: Int
    public var maxQueue: Int?
    public var queueTimeoutSeconds: Double
    public let temporaryChat, chatOnly, webTaskApprovalsEnabled, macAppApprovalsEnabled: Bool
    public let promptCacheTTLSeconds, processSessionMaxPromptBytes: Int
    public let processSessionModels: [String]
    public let taskPreferConversationAllow, taskApprovalWatcherRunning: Bool?
    public let modelConcurrencyLimits: [String: Int]?

    enum CodingKeys: String, CodingKey {
        case maxConcurrency = "max_concurrency", maxQueue = "max_queue", queueTimeoutSeconds = "queue_timeout_seconds"
        case temporaryChat = "temporary_chat", promptCacheTTLSeconds = "prompt_cache_ttl_seconds"
        case processSessionModels = "process_session_models", processSessionMaxPromptBytes = "process_session_max_prompt_bytes"
        case chatOnly = "chat_only", webTaskApprovalsEnabled = "web_task_approvals_enabled"
        case taskPreferConversationAllow = "task_prefer_conversation_allow"
        case taskApprovalWatcherRunning = "task_approval_watcher_running"
        case macAppApprovalsEnabled = "mac_app_approvals_enabled", modelConcurrencyLimits = "model_concurrency_limits"
    }
}

public struct GatewayConfigPatch: Sendable, Equatable {
    public var maxConcurrency, maxQueue: Int?
    public var updateMaxQueue: Bool
    public var queueTimeoutSeconds: Double?
    public var webTaskApprovalsEnabled, taskPreferConversationAllow: Bool?

    public init(
        maxConcurrency: Int? = nil, maxQueue: Int? = nil, updateMaxQueue: Bool = false,
        queueTimeoutSeconds: Double? = nil, webTaskApprovalsEnabled: Bool? = nil, taskPreferConversationAllow: Bool? = nil
    ) {
        self.maxConcurrency = maxConcurrency; self.maxQueue = maxQueue; self.updateMaxQueue = updateMaxQueue
        self.queueTimeoutSeconds = queueTimeoutSeconds
        self.webTaskApprovalsEnabled = webTaskApprovalsEnabled; self.taskPreferConversationAllow = taskPreferConversationAllow
    }

    public func toJSONObject() -> [String: Any] {
        var obj: [String: Any] = [:]
        if let maxConcurrency { obj["max_concurrency"] = maxConcurrency }
        if updateMaxQueue { obj["max_queue"] = maxQueue ?? NSNull() }
        if let queueTimeoutSeconds { obj["queue_timeout_seconds"] = queueTimeoutSeconds }
        if let webTaskApprovalsEnabled { obj["web_task_approvals_enabled"] = webTaskApprovalsEnabled }
        if let taskPreferConversationAllow { obj["task_prefer_conversation_allow"] = taskPreferConversationAllow }
        return obj
    }
}
