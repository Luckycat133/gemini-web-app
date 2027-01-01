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

    func requestRawWithStatus(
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

    func extractErrorMessage(from data: Data) -> String {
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
}
