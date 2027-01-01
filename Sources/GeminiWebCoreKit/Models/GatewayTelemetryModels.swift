import Foundation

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
