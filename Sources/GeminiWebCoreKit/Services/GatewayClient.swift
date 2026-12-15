import Foundation

public enum GatewayClientError: Error, LocalizedError, Sendable {
    case invalidURL(String)
    case httpError(statusCode: Int, message: String)
    case invalidResponse

    public var errorDescription: String? {
        switch self {
        case .invalidURL(let raw):
            return "Invalid gateway URL: \(raw)"
        case .httpError(let code, let message):
            return message.isEmpty ? "Gateway HTTP \(code)" : "Gateway HTTP \(code): \(message)"
        case .invalidResponse:
            return "Invalid HTTP response from gateway"
        }
    }
}

public final class GatewayClient: Sendable {
    public let baseURL: URL
    public let apiKey: String?
    private let session: URLSession

    public init(
        baseURL: URL = URL(string: "http://127.0.0.1:18090")!,
        apiKey: String? = nil,
        session: URLSession = .shared
    ) {
        self.baseURL = baseURL
        let trimmed = apiKey?.trimmingCharacters(in: .whitespacesAndNewlines)
        self.apiKey = (trimmed?.isEmpty == false) ? trimmed : nil
        self.session = session
    }

    public func fetchHealth() async throws -> GatewayHealth {
        try await requestJSON(path: "/health", method: "GET")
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

    public func fetchQuota() async throws -> QuotaSummary {
        let data = try await requestRaw(path: "/v1/quota", method: "GET")
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw GatewayClientError.invalidResponse
        }
        let ok = (root["ok"] as? Bool) ?? false
        let error = root["error"] as? String
        let payload = root["data"] as? [String: Any]
        let tier = extractTier(from: payload)
        let abuseStatus = (payload?["abuse_status"] as? String)
            ?? ((payload?["abuse"] as? [String: Any])?["status"] as? String)
        let buckets = extractQuotaBuckets(from: payload)
        return QuotaSummary(ok: ok, tier: tier, abuseStatus: abuseStatus, buckets: buckets, error: error)
    }

    private func requestJSON<T: Decodable>(
        path: String,
        method: String,
        queryItems: [URLQueryItem] = [],
        body: Data? = nil
    ) async throws -> T {
        let data = try await requestRaw(path: path, method: method, queryItems: queryItems, body: body)
        return try JSONDecoder().decode(T.self, from: data)
    }

    private func requestRaw(
        path: String,
        method: String,
        queryItems: [URLQueryItem] = [],
        body: Data? = nil
    ) async throws -> Data {
        guard var components = URLComponents(url: baseURL, resolvingAgainstBaseURL: false) else {
            throw GatewayClientError.invalidURL(baseURL.absoluteString)
        }
        let cleanBase = components.path.hasSuffix("/") ? String(components.path.dropLast()) : components.path
        components.path = cleanBase + path
        if !queryItems.isEmpty {
            components.queryItems = queryItems
        }
        guard let url = components.url else {
            throw GatewayClientError.invalidURL(path)
        }

        var req = URLRequest(url: url)
        req.httpMethod = method
        req.timeoutInterval = 10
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
        guard (200...299).contains(http.statusCode) else {
            let msg = extractErrorMessage(from: data)
            throw GatewayClientError.httpError(statusCode: http.statusCode, message: msg)
        }
        return data
    }

    private func extractErrorMessage(from data: Data) -> String {
        if let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            if let err = obj["error"] as? [String: Any], let msg = err["message"] as? String {
                return msg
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

        if let rawList = (payload["quotas"] as? [[String: Any]]) ?? (payload["buckets"] as? [[String: Any]]) {
            for (idx, item) in rawList.enumerated() {
                let label = (item["label"] as? String)
                    ?? (item["name"] as? String)
                    ?? (item["model"] as? String)
                    ?? "Quota \(idx + 1)"
                let remaining = (item["remaining"] as? Int) ?? (item["remaining_credits"] as? Int)
                let limit = (item["limit"] as? Int) ?? (item["total_credits"] as? Int) ?? (item["max"] as? Int)
                let resetAt = (item["reset_at"] as? String) ?? (item["resets_at"] as? String) ?? (item["reset"] as? String)
                buckets.append(QuotaBucket(id: "\(label)-\(idx)", label: label, remaining: remaining, limit: limit, resetAt: resetAt))
            }
        } else if let rawMap = (payload["quotas"] as? [String: Any]) ?? (payload["models"] as? [String: Any]) {
            for (key, value) in rawMap.sorted(by: { $0.key < $1.key }) {
                if let item = value as? [String: Any] {
                    let remaining = (item["remaining"] as? Int) ?? (item["remaining_credits"] as? Int)
                    let limit = (item["limit"] as? Int) ?? (item["total_credits"] as? Int) ?? (item["max"] as? Int)
                    let resetAt = (item["reset_at"] as? String) ?? (item["resets_at"] as? String)
                    buckets.append(QuotaBucket(id: key, label: key, remaining: remaining, limit: limit, resetAt: resetAt))
                }
            }
        }

        if buckets.isEmpty {
            let rem = (payload["remaining"] as? Int) ?? (payload["remaining_credits"] as? Int)
            let lim = (payload["limit"] as? Int) ?? (payload["total_credits"] as? Int)
            let reset = (payload["reset_at"] as? String) ?? (payload["resets_at"] as? String)
            if rem != nil || lim != nil {
                buckets.append(QuotaBucket(id: "account", label: "Credits", remaining: rem, limit: lim, resetAt: reset))
            }
        }

        return buckets
    }
}
