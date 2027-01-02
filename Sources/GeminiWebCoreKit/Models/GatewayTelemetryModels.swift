import Foundation

public struct UsageCounters: Codable, Sendable, Equatable {
    public let requestsTotal, requestsOK, requestsFailed, stickyHits, stickyMisses, toolCallsTotal: Int
    public let inputTokensEst, outputTokensEst, cachedTokensEst, totalElapsedMs, avgLatencyMs: Int
    public let avgTtftMs, toolAmnesiaRetries, cannedRefusalRetries: Int?

    enum CodingKeys: String, CodingKey {
        case requestsTotal = "requests_total", requestsOK = "requests_ok", requestsFailed = "requests_failed"
        case stickyHits = "sticky_hits", stickyMisses = "sticky_misses", toolCallsTotal = "tool_calls_total"
        case inputTokensEst = "input_tokens_est", outputTokensEst = "output_tokens_est", cachedTokensEst = "cached_tokens_est"
        case totalElapsedMs = "total_elapsed_ms", avgLatencyMs = "avg_latency_ms", avgTtftMs = "avg_ttft_ms"
        case toolAmnesiaRetries = "tool_amnesia_retries", cannedRefusalRetries = "canned_refusal_retries"
    }

    public var successRate: Double {
        requestsTotal > 0 ? Double(requestsOK) / Double(requestsTotal) : 1.0
    }

    public var stickyHitRate: Double {
        let total = stickyHits + stickyMisses
        return total > 0 ? Double(stickyHits) / Double(total) : 0.0
    }
}

public struct StickyStats: Codable, Sendable, Equatable {
    public let sessions, chats, hits, misses, ttlSeconds: Int
    enum CodingKeys: String, CodingKey { case sessions, chats, hits, misses; case ttlSeconds = "ttl_seconds" }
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
        case startedAt = "started_at", uptimeSeconds = "uptime_seconds", byModel = "by_model"
        case processSessionCooldowns = "process_session_cooldowns", webTaskApprovals = "web_task_approvals"
    }
}

public struct GatewayRequestRecord: Codable, Sendable, Equatable, Identifiable {
    public let id, endpoint, model, thinkingLevel, transport, status: String
    public let timestamp: Double
    public let temporary, stickyHit: Bool
    public let toolsCount, toolCallsCount, inputTokensEst, outputTokensEst, cachedTokensEst, waitMs, elapsedMs: Int
    public let ttftMs, retryCount: Int?
    public let errorType, errorCode, retryReason: String?

    enum CodingKeys: String, CodingKey {
        case id, timestamp, endpoint, model, transport, temporary, status
        case thinkingLevel = "thinking_level", stickyHit = "sticky_hit"
        case toolsCount = "tools_count", toolCallsCount = "tool_calls_count"
        case inputTokensEst = "input_tokens_est", outputTokensEst = "output_tokens_est", cachedTokensEst = "cached_tokens_est"
        case waitMs = "wait_ms", elapsedMs = "elapsed_ms", ttftMs = "ttft_ms"
        case errorType = "error_type", errorCode = "error_code", retryCount = "retry_count", retryReason = "retry_reason"
    }
}

public struct GatewayRequestsResponse: Codable, Sendable, Equatable {
    public let count: Int
    public let requests: [GatewayRequestRecord]
}

public struct QuotaBucket: Sendable, Equatable, Identifiable {
    public let id, label: String
    public let remaining, limit: Int?
    public let resetAt: String?
    public let usagePercentage: Double?

    public init(id: String, label: String, remaining: Int?, limit: Int?, resetAt: String?, usagePercentage: Double? = nil) {
        self.id = id; self.label = label; self.remaining = remaining
        self.limit = limit; self.resetAt = resetAt; self.usagePercentage = usagePercentage
    }
}

public struct QuotaSummary: Sendable, Equatable {
    public let ok: Bool
    public let tier, abuseStatus, error: String?
    public let buckets: [QuotaBucket]
    public let aiCreditsRemaining: Int?

    public init(ok: Bool, tier: String?, abuseStatus: String?, buckets: [QuotaBucket], error: String?, aiCreditsRemaining: Int? = nil) {
        self.ok = ok; self.tier = tier; self.abuseStatus = abuseStatus
        self.buckets = buckets; self.error = error; self.aiCreditsRemaining = aiCreditsRemaining
    }
}
