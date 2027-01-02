import Foundation

public enum GatewayClientError: Error, LocalizedError, Sendable {
    case invalidURL(String)
    case httpError(statusCode: Int, message: String)
    case invalidResponse
    case responseTooLarge(Int)

    public var errorDescription: String? {
        switch self {
        case .invalidURL(let raw): "Invalid gateway URL: \(raw)"
        case .httpError(let code, let msg): msg.isEmpty ? "Gateway HTTP \(code)" : "Gateway HTTP \(code): \(msg)"
        case .invalidResponse: "Invalid HTTP response from gateway"
        case .responseTooLarge(let bytes): "Gateway response exceeded maximum size of \(bytes) bytes"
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
        guard let scheme = url.scheme?.lowercased(), let host = url.host?.lowercased(), !host.isEmpty else { return false }
        if scheme == "https" { return true }
        guard scheme == "http" else { return false }
        if ["127.0.0.1", "localhost", "::1", "[::1]"].contains(host) || host.hasSuffix(".localhost") || host.hasSuffix(".test") || host.hasSuffix(".local") {
            return true
        }
        let parts = host.split(separator: ".")
        guard parts.count == 4, let a = UInt8(parts[0]), let b = UInt8(parts[1]), UInt8(parts[2]) != nil, UInt8(parts[3]) != nil else { return false }
        return a == 10 || (a == 172 && (16...31).contains(b)) || (a == 192 && b == 168)
    }

    public struct ModelsResponse: Decodable, Sendable {
        public let data: [ModelEntry]
        public struct ModelEntry: Decodable, Sendable, Equatable {
            public let id: String
            public let name, upstreamModelId: String?
            public let effortLevels: [String]?
            enum CodingKeys: String, CodingKey {
                case id, name
                case effortLevels = "effort_levels"
                case upstreamModelId = "upstream_model_id"
            }
        }
    }

    public func fetchHealth() async throws -> GatewayHealth { try await requestJSON(path: "/health", method: "GET") }
    public func fetchModelEntries() async throws -> [ModelsResponse.ModelEntry] { (try await requestJSON(path: "/v1/models", method: "GET") as ModelsResponse).data }
    public func fetchModels() async throws -> [String] { try await fetchModelEntries().map(\.id) }
    public func fetchQueue() async throws -> GatewayQueueSnapshot { try await requestJSON(path: "/v1/gateway/queue", method: "GET") }
    public func fetchConfig() async throws -> GatewayRuntimeConfig { try await requestJSON(path: "/v1/gateway/config", method: "GET") }
    public func fetchStats() async throws -> GatewayStats { try await requestJSON(path: "/v1/gateway/stats", method: "GET") }

    public func patchConfig(_ patch: GatewayConfigPatch) async throws -> GatewayRuntimeConfig {
        try await requestJSON(path: "/v1/gateway/config", method: "PATCH", body: try JSONSerialization.data(withJSONObject: patch.toJSONObject()))
    }

    public func fetchRequests(limit: Int = 50, model: String? = nil, status: String? = nil) async throws -> GatewayRequestsResponse {
        var items = [URLQueryItem(name: "limit", value: String(max(1, min(200, limit))))]
        if let model, !model.isEmpty { items.append(URLQueryItem(name: "model", value: model)) }
        if let status, !status.isEmpty { items.append(URLQueryItem(name: "status", value: status)) }
        return try await requestJSON(path: "/v1/gateway/requests", method: "GET", queryItems: items)
    }

    public func fetchMCPStatus(limit: Int = 30) async throws -> MCPMonitorSnapshot {
        try await requestJSON(path: "/v1/gateway/mcp-status", method: "GET", queryItems: [URLQueryItem(name: "limit", value: String(max(1, min(200, limit))))])
    }

    public func fetchQuota() async throws -> QuotaSummary {
        let (data, code) = try await requestRawWithStatus(path: "/v1/quota", method: "GET", timeoutInterval: 25)
        if code == 503, let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            return parseQuotaSummary(from: root, fallbackError: "Gateway HTTP 503", forceNotOK: true)
        }
        guard (200...299).contains(code) else {
            throw GatewayClientError.httpError(statusCode: code, message: extractErrorMessage(from: data))
        }
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw GatewayClientError.invalidResponse
        }
        return parseQuotaSummary(from: root, fallbackError: nil, forceNotOK: false)
    }

    private func requestJSON<T: Decodable>(path: String, method: String, queryItems: [URLQueryItem] = [], body: Data? = nil) async throws -> T {
        let (data, code) = try await requestRawWithStatus(path: path, method: method, queryItems: queryItems, body: body)
        guard (200...299).contains(code) else { throw GatewayClientError.httpError(statusCode: code, message: extractErrorMessage(from: data)) }
        return try Self.jsonDecoder.decode(T.self, from: data)
    }

    private func requestRawWithStatus(path: String, method: String, queryItems: [URLQueryItem] = [], body: Data? = nil, timeoutInterval: TimeInterval = 10) async throws -> (Data, Int) {
        guard Self.isAllowedGatewayURL(baseURL), var components = URLComponents(url: baseURL, resolvingAgainstBaseURL: false) else {
            throw GatewayClientError.invalidURL(baseURL.absoluteString)
        }
        components.path = (components.path.hasSuffix("/") ? String(components.path.dropLast()) : components.path) + path
        if !queryItems.isEmpty { components.queryItems = queryItems }
        guard let url = components.url, Self.isAllowedGatewayURL(url) else { throw GatewayClientError.invalidURL(path) }

        var req = URLRequest(url: url)
        req.httpMethod = method
        req.timeoutInterval = timeoutInterval
        if let apiKey { req.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization") }
        if let body {
            req.httpBody = body
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        let (data, response) = try await session.data(for: req)
        guard let http = response as? HTTPURLResponse else { throw GatewayClientError.invalidResponse }
        if (http.expectedContentLength != NSURLSessionTransferSizeUnknown && http.expectedContentLength > Int64(maxResponseBytes)) || data.count > maxResponseBytes {
            throw GatewayClientError.responseTooLarge(maxResponseBytes)
        }
        return (data, http.statusCode)
    }

    private func extractErrorMessage(from data: Data) -> String {
        if let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            if let err = obj["error"] as? [String: Any], let msg = err["message"] as? String {
                var parts = [msg]
                if let cd = Self.parseInt(err["retry_cooldown_seconds"]), cd > 0 { parts.append("cooldown \(cd)s") }
                if let hint = err["hint"] as? String, !hint.isEmpty { parts.append(hint) }
                return parts.joined(separator: " · ")
            }
            if let err = obj["error"] as? String { return err }
        }
        return String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    }

    private func parseQuotaSummary(from root: [String: Any], fallbackError: String?, forceNotOK: Bool) -> QuotaSummary {
        let rawErr = ((root["error"] as? String) ?? ((root["error"] as? [String: Any])?["message"] as? String))?.trimmingCharacters(in: .whitespacesAndNewlines)
        let payload = root["data"] as? [String: Any]
        let readTier: ([String: Any]?) -> String? = { ($0?["tier"] as? String) ?? (($0?["tier"] as? [String: Any])?["label"] as? String) }
        return QuotaSummary(
            ok: forceNotOK ? false : ((root["ok"] as? Bool) ?? false),
            tier: readTier(payload) ?? readTier(payload?["account"] as? [String: Any]),
            abuseStatus: (payload?["abuse_status"] as? String) ?? ((payload?["abuse"] as? [String: Any])?["status"] as? String),
            buckets: extractQuotaBuckets(from: payload),
            error: (rawErr?.isEmpty == false) ? rawErr : fallbackError,
            aiCreditsRemaining: Self.parseInt(payload?["ai_credits_remaining"])
        )
    }

    private func extractQuotaBuckets(from payload: [String: Any]?) -> [QuotaBucket] {
        guard let payload else { return [] }
        func makeBucket(id: String, from d: [String: Any], defaultLabel: String) -> QuotaBucket {
            QuotaBucket(
                id: id,
                label: (d["label"] as? String) ?? (d["name"] as? String) ?? (d["model"] as? String) ?? defaultLabel,
                remaining: Self.parseInt(d["remaining_credits"]) ?? Self.parseInt(d["remaining"]),
                limit: Self.parseInt(d["total_credits"]) ?? Self.parseInt(d["limit"]) ?? Self.parseInt(d["max"]),
                resetAt: (d["reset_at"] as? String) ?? (d["resets_at"] as? String) ?? (d["reset"] as? String),
                usagePercentage: Self.parseDouble(d["usage_percentage"])
            )
        }
        var buckets = [("current_5h", "5h Window"), ("weekly", "Weekly")].compactMap { key, label -> QuotaBucket? in
            guard let d = payload[key] as? [String: Any] else { return nil }
            let b = makeBucket(id: key, from: d, defaultLabel: label)
            return (b.remaining != nil || b.limit != nil || b.usagePercentage != nil || b.resetAt != nil) ? b : nil
        }
        if buckets.isEmpty {
            if let list = (payload["quotas"] as? [[String: Any]]) ?? (payload["buckets"] as? [[String: Any]]) {
                buckets = list.enumerated().map { idx, d in
                    let b = makeBucket(id: "", from: d, defaultLabel: "Quota \(idx + 1)")
                    return QuotaBucket(id: "\(b.label)-\(idx)", label: b.label, remaining: b.remaining, limit: b.limit, resetAt: b.resetAt, usagePercentage: b.usagePercentage)
                }
            } else if let rawMap = (payload["quotas"] as? [String: Any]) ?? (payload["models"] as? [String: Any]) {
                buckets = rawMap.keys.sorted().compactMap { k in (rawMap[k] as? [String: Any]).map { makeBucket(id: k, from: $0, defaultLabel: k) } }
            }
        }
        if let ai = Self.parseInt(payload["ai_credits_remaining"]) {
            buckets.append(QuotaBucket(id: "ai_credits", label: "AI Credits", remaining: ai, limit: nil, resetAt: nil))
        }
        if buckets.isEmpty {
            let rem = Self.parseInt(payload["remaining"]) ?? Self.parseInt(payload["remaining_credits"])
            let lim = Self.parseInt(payload["limit"]) ?? Self.parseInt(payload["total_credits"])
            if rem != nil || lim != nil {
                buckets.append(QuotaBucket(id: "account", label: "Credits", remaining: rem, limit: lim, resetAt: (payload["reset_at"] as? String) ?? (payload["resets_at"] as? String)))
            }
        }
        return buckets
    }

    static func parseInt(_ value: Any?) -> Int? {
        guard let num = value as? NSNumber, CFGetTypeID(num) != CFBooleanGetTypeID() else { return nil }
        return num.intValue
    }

    static func parseDouble(_ value: Any?) -> Double? {
        guard let num = value as? NSNumber, CFGetTypeID(num) != CFBooleanGetTypeID() else { return nil }
        return num.doubleValue
    }
}
