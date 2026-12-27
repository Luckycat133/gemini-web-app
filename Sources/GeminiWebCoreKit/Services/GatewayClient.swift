import Foundation

public enum GatewayClientError: Error, LocalizedError, Sendable {
    case invalidURL(String)
    case httpError(statusCode: Int, message: String)
    case invalidResponse
    case responseTooLarge(Int)

    public var errorDescription: String? {
        switch self {
        case .invalidURL(let raw):
            return "Invalid gateway URL: \(raw)"
        case .httpError(let code, let message):
            return message.isEmpty ? "Gateway HTTP \(code)" : "Gateway HTTP \(code): \(message)"
        case .invalidResponse:
            return "Invalid HTTP response from gateway"
        case .responseTooLarge(let bytes):
            return "Gateway response exceeded maximum size of \(bytes) bytes"
        }
    }
}

public final class GatewayClient: Sendable {
    public static let defaultMaxResponseBytes = 10 * 1024 * 1024
    private static let jsonDecoder = JSONDecoder()

    public let baseURL: URL
    public let apiKey: String?
    private let session: URLSession
    private let maxResponseBytes: Int

    public init(
        baseURL: URL = URL(string: "http://127.0.0.1:18090")!,
        apiKey: String? = nil,
        session: URLSession = .shared,
        maxResponseBytes: Int = GatewayClient.defaultMaxResponseBytes
    ) {
        self.baseURL = baseURL
        let trimmed = apiKey?.trimmingCharacters(in: .whitespacesAndNewlines)
        self.apiKey = (trimmed?.isEmpty == false) ? trimmed : nil
        self.session = session
        self.maxResponseBytes = max(1024, maxResponseBytes)
    }

    public static func isAllowedGatewayURL(_ url: URL) -> Bool {
        guard let scheme = url.scheme?.lowercased(), let host = url.host?.lowercased() else {
            return false
        }
        if scheme == "https" {
            return !host.isEmpty
        }
        if scheme == "http" {
            if host == "127.0.0.1" || host == "localhost" || host == "::1" || host == "[::1]" {
                return true
            }
            // Allow RFC 6761 loopback subdomains, .local mDNS hosts, and RFC 2606 synthetic test hosts.
            if host.hasSuffix(".localhost") || host.hasSuffix(".test") || host.hasSuffix(".local") {
                return true
            }
            if Self.isPrivateRFC1918IPv4(host) {
                return true
            }
            return false
        }
        return false
    }

    private static func isPrivateRFC1918IPv4(_ host: String) -> Bool {
        let parts = host.split(separator: ".")
        guard parts.count == 4,
              let a = UInt8(parts[0]),
              let b = UInt8(parts[1]),
              UInt8(parts[2]) != nil,
              UInt8(parts[3]) != nil
        else {
            return false
        }
        if a == 10 { return true }
        if a == 172 && (16...31).contains(b) { return true }
        if a == 192 && b == 168 { return true }
        return false
    }

    public struct ModelsResponse: Decodable, Sendable {
        public let data: [ModelEntry]

        public struct ModelEntry: Decodable, Sendable, Equatable {
            public let id: String
            public let name: String?
            public let effortLevels: [String]?
            public let upstreamModelId: String?

            enum CodingKeys: String, CodingKey {
                case id, name
                case effortLevels = "effort_levels"
                case upstreamModelId = "upstream_model_id"
            }
        }
    }

    public func fetchHealth() async throws -> GatewayHealth {
        try await requestJSON(path: "/health", method: "GET")
    }

    public func fetchModelEntries() async throws -> [ModelsResponse.ModelEntry] {
        let response: ModelsResponse = try await requestJSON(path: "/v1/models", method: "GET")
        return response.data
    }

    public func fetchModels() async throws -> [String] {
        try await fetchModelEntries().map(\.id)
    }

    public func fetchQueue() async throws -> GatewayQueueSnapshot {
        try await requestJSON(path: "/v1/gateway/queue", method: "GET")
    }

    public func fetchConfig() async throws -> GatewayRuntimeConfig {
        try await requestJSON(path: "/v1/gateway/config", method: "GET")
    }

    public func patchConfig(_ patch: GatewayConfigPatch) async throws -> GatewayRuntimeConfig {
        let bodyData = try JSONSerialization.data(withJSONObject: patch.toJSONObject(), options: [])
        return try await requestJSON(path: "/v1/gateway/config", method: "PATCH", body: bodyData)
    }

    public func fetchStats() async throws -> GatewayStats {
        try await requestJSON(path: "/v1/gateway/stats", method: "GET")
    }

    public func fetchRequests(
        limit: Int = 50,
        model: String? = nil,
        status: String? = nil
    ) async throws -> GatewayRequestsResponse {
        var queryItems: [URLQueryItem] = [URLQueryItem(name: "limit", value: String(max(1, min(200, limit))))]
        if let model, !model.isEmpty {
            queryItems.append(URLQueryItem(name: "model", value: model))
        }
        if let status, !status.isEmpty {
            queryItems.append(URLQueryItem(name: "status", value: status))
        }
        return try await requestJSON(path: "/v1/gateway/requests", method: "GET", queryItems: queryItems)
    }

    public func fetchMCPStatus(limit: Int = 30) async throws -> MCPMonitorSnapshot {
        let queryItems = [URLQueryItem(name: "limit", value: String(max(1, min(200, limit))))]
        return try await requestJSON(path: "/v1/gateway/mcp-status", method: "GET", queryItems: queryItems)
    }

    public func fetchQuota() async throws -> QuotaSummary {
        let (data, statusCode) = try await requestRawWithStatus(path: "/v1/quota", method: "GET", timeoutInterval: 25)
        if statusCode == 503 {
            if let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                return parseQuotaSummary(from: root, fallbackError: "Gateway HTTP 503", forceNotOK: true)
            }
            let msg = extractErrorMessage(from: data)
            throw GatewayClientError.httpError(statusCode: statusCode, message: msg)
        }
        guard (200...299).contains(statusCode) else {
            let msg = extractErrorMessage(from: data)
            throw GatewayClientError.httpError(statusCode: statusCode, message: msg)
        }
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw GatewayClientError.invalidResponse
        }
        return parseQuotaSummary(from: root, fallbackError: nil, forceNotOK: false)
    }

    private func parseQuotaSummary(
        from root: [String: Any],
        fallbackError: String?,
        forceNotOK: Bool
    ) -> QuotaSummary {
        let ok = forceNotOK ? false : ((root["ok"] as? Bool) ?? false)
        let rawError = (root["error"] as? String)
            ?? ((root["error"] as? [String: Any])?["message"] as? String)
        let trimmedErr = rawError?.trimmingCharacters(in: .whitespacesAndNewlines)
        let error: String? = (trimmedErr?.isEmpty == false) ? trimmedErr : fallbackError
        let payload = root["data"] as? [String: Any]
        let tier = extractTier(from: payload)
        let abuseStatus = (payload?["abuse_status"] as? String)
            ?? ((payload?["abuse"] as? [String: Any])?["status"] as? String)
        let buckets = extractQuotaBuckets(from: payload)
        let aiCredits = Self.parseInt(payload?["ai_credits_remaining"])
        return QuotaSummary(
            ok: ok,
            tier: tier,
            abuseStatus: abuseStatus,
            buckets: buckets,
            error: error,
            aiCreditsRemaining: aiCredits
        )
    }

    private func requestJSON<T: Decodable>(
        path: String,
        method: String,
        queryItems: [URLQueryItem] = [],
        body: Data? = nil
    ) async throws -> T {
        let data = try await requestRaw(path: path, method: method, queryItems: queryItems, body: body)
        return try Self.jsonDecoder.decode(T.self, from: data)
    }

    private func requestRaw(
        path: String,
        method: String,
        queryItems: [URLQueryItem] = [],
        body: Data? = nil
    ) async throws -> Data {
        let (data, statusCode) = try await requestRawWithStatus(
            path: path,
            method: method,
            queryItems: queryItems,
            body: body
        )
        guard (200...299).contains(statusCode) else {
            let msg = extractErrorMessage(from: data)
            throw GatewayClientError.httpError(statusCode: statusCode, message: msg)
        }
        return data
    }

    private func requestRawWithStatus(
        path: String,
        method: String,
        queryItems: [URLQueryItem] = [],
        body: Data? = nil,
        timeoutInterval: TimeInterval = 10
    ) async throws -> (Data, Int) {
        guard Self.isAllowedGatewayURL(baseURL),
              var components = URLComponents(url: baseURL, resolvingAgainstBaseURL: false) else {
            throw GatewayClientError.invalidURL(baseURL.absoluteString)
        }
        let cleanBase = components.path.hasSuffix("/") ? String(components.path.dropLast()) : components.path
        components.path = cleanBase + path
        if !queryItems.isEmpty {
            components.queryItems = queryItems
        }
        guard let url = components.url, Self.isAllowedGatewayURL(url) else {
            throw GatewayClientError.invalidURL(path)
        }

        var req = URLRequest(url: url)
        req.httpMethod = method
        req.timeoutInterval = timeoutInterval
        if let apiKey {
            req.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        }
        if let body {
            req.httpBody = body
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }

        let (data, response) = try await session.data(for: req)
        guard let http = response as? HTTPURLResponse else {
            throw GatewayClientError.invalidResponse
        }
        if http.expectedContentLength != NSURLSessionTransferSizeUnknown,
           http.expectedContentLength >= 0,
           http.expectedContentLength > Int64(maxResponseBytes) {
            throw GatewayClientError.responseTooLarge(maxResponseBytes)
        }
        if data.count > maxResponseBytes {
            throw GatewayClientError.responseTooLarge(maxResponseBytes)
        }
        return (data, http.statusCode)
    }

    private func extractErrorMessage(from data: Data) -> String {
        if let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            if let err = obj["error"] as? [String: Any], let msg = err["message"] as? String {
                var parts = [msg]
                if let cooldown = Self.parseInt(err["retry_cooldown_seconds"]), cooldown > 0 {
                    parts.append("cooldown \(cooldown)s")
                }
                if let hint = err["hint"] as? String, !hint.isEmpty {
                    parts.append(hint)
                }
                return parts.joined(separator: " · ")
            }
            if let err = obj["error"] as? String {
                return err
            }
        }
        return String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    }

    private func extractTier(from payload: [String: Any]?) -> String? {
        guard let payload else { return nil }
        if let tier = payload["tier"] as? String {
            return tier
        }
        if let tierDict = payload["tier"] as? [String: Any], let label = tierDict["label"] as? String {
            return label
        }
        if let account = payload["account"] as? [String: Any] {
            if let tier = account["tier"] as? String { return tier }
            if let tierDict = account["tier"] as? [String: Any], let label = tierDict["label"] as? String {
                return label
            }
        }
        return nil
    }

    private func extractQuotaBuckets(from payload: [String: Any]?) -> [QuotaBucket] {
        guard let payload else { return [] }
        var buckets: [QuotaBucket] = []

        func extractQuotaBucketFields(from item: [String: Any], defaultLabel: String? = nil) -> (label: String, remaining: Int?, limit: Int?, resetAt: String?, usagePercentage: Double?) {
            let label = (item["label"] as? String)
                ?? (item["name"] as? String)
                ?? (item["model"] as? String)
                ?? defaultLabel
                ?? "Quota"
            let remaining = Self.parseInt(item["remaining_credits"]) ?? Self.parseInt(item["remaining"])
            let limit = Self.parseInt(item["total_credits"]) ?? Self.parseInt(item["limit"]) ?? Self.parseInt(item["max"])
            let resetAt = (item["reset_at"] as? String) ?? (item["resets_at"] as? String) ?? (item["reset"] as? String)
            let usagePct = Self.parseDouble(item["usage_percentage"])
            return (label, remaining, limit, resetAt, usagePct)
        }

        // Live gemini-web-core 0.1.11+ schema: data.current_5h, data.weekly, data.ai_credits_remaining
        let windowSpecs: [(key: String, defaultLabel: String)] = [
            ("current_5h", "5h Window"),
            ("weekly", "Weekly"),
        ]
        for spec in windowSpecs {
            if let item = payload[spec.key] as? [String: Any] {
                let fields = extractQuotaBucketFields(from: item, defaultLabel: spec.defaultLabel)
                if fields.remaining != nil || fields.limit != nil || fields.usagePercentage != nil || fields.resetAt != nil {
                    buckets.append(QuotaBucket(
                        id: spec.key,
                        label: fields.label,
                        remaining: fields.remaining,
                        limit: fields.limit,
                        resetAt: fields.resetAt,
                        usagePercentage: fields.usagePercentage
                    ))
                }
            }
        }

        // Fall back to flexible list/map schemas when windowed buckets are not present
        if buckets.isEmpty {
            if let rawList = (payload["quotas"] as? [[String: Any]]) ?? (payload["buckets"] as? [[String: Any]]) {
                for (idx, item) in rawList.enumerated() {
                    let fields = extractQuotaBucketFields(from: item, defaultLabel: "Quota \(idx + 1)")
                    buckets.append(QuotaBucket(
                        id: "\(fields.label)-\(idx)",
                        label: fields.label,
                        remaining: fields.remaining,
                        limit: fields.limit,
                        resetAt: fields.resetAt,
                        usagePercentage: fields.usagePercentage
                    ))
                }
            } else if let rawMap = (payload["quotas"] as? [String: Any]) ?? (payload["models"] as? [String: Any]) {
                for (key, value) in rawMap.sorted(by: { $0.key < $1.key }) {
                    if let item = value as? [String: Any] {
                        let fields = extractQuotaBucketFields(from: item, defaultLabel: key)
                        buckets.append(QuotaBucket(
                            id: key,
                            label: key,
                            remaining: fields.remaining,
                            limit: fields.limit,
                            resetAt: fields.resetAt,
                            usagePercentage: fields.usagePercentage
                        ))
                    }
                }
            }
        }

        if let aiCredits = Self.parseInt(payload["ai_credits_remaining"]) {
            buckets.append(QuotaBucket(
                id: "ai_credits",
                label: "AI Credits",
                remaining: aiCredits,
                limit: nil,
                resetAt: nil
            ))
        }

        if buckets.isEmpty {
            let rem = Self.parseInt(payload["remaining"]) ?? Self.parseInt(payload["remaining_credits"])
            let lim = Self.parseInt(payload["limit"]) ?? Self.parseInt(payload["total_credits"])
            let reset = (payload["reset_at"] as? String) ?? (payload["resets_at"] as? String)
            if rem != nil || lim != nil {
                buckets.append(QuotaBucket(id: "account", label: "Credits", remaining: rem, limit: lim, resetAt: reset))
            }
        }

        return buckets
    }

    private static func parseInt(_ value: Any?) -> Int? {
        guard let num = value as? NSNumber else { return nil }
        if CFGetTypeID(num) == CFBooleanGetTypeID() { return nil }
        return num.intValue
    }

    private static func parseDouble(_ value: Any?) -> Double? {
        guard let num = value as? NSNumber else { return nil }
        if CFGetTypeID(num) == CFBooleanGetTypeID() { return nil }
        return num.doubleValue
    }
}
