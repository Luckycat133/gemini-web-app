import Foundation

/// Probes gateway `/health`, `/v1/models`, and `/v1/quota` in parallel with redacted diagnostics.
public struct EndpointPreflightService: Sendable {
    private let urlSession: URLSession

    public init(urlSession: URLSession = .shared) {
        self.urlSession = urlSession
    }

    public func run(baseURL: URL, apiKey: String? = nil) async -> EndpointPreflightReport {
        let trimmedKey = apiKey?.trimmingCharacters(in: .whitespacesAndNewlines)
        let activeKey = (trimmedKey?.isEmpty == false) ? trimmedKey : nil

        async let health = probe(id: "health", path: "/health", baseURL: baseURL, apiKey: activeKey, timeout: 6) { data, _ in
            guard let h = try? JSONDecoder().decode(GatewayHealth.self, from: data) else { return (.degraded, "Invalid JSON") }
            return (h.isDegraded ? .degraded : .ok, h.isDegraded ? (h.degradedReasons?.first ?? h.version) : "v\(h.version)")
        }
        async let models = probe(id: "models", path: "/v1/models", baseURL: baseURL, apiKey: activeKey, timeout: 6) { data, _ in
            guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let list = root["data"] as? [[String: Any]]
            else { return (.degraded, "Invalid JSON") }
            return (list.isEmpty ? .degraded : .ok, "\(list.count)")
        }
        async let quota = probe(id: "quota", path: "/v1/quota", baseURL: baseURL, apiKey: activeKey, timeout: 10) { data, code in
            guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return (.degraded, "Invalid JSON") }
            if (root["ok"] as? Bool) ?? true { return (.ok, "OK") }
            return (.degraded, Self.redact((root["error"] as? String) ?? "HTTP \(code)", apiKey: activeKey))
        }

        let items = await [health, models, quota]
        let worst = items.map(\.status).max(by: { $0.severityRank < $1.severityRank }) ?? .ok
        return EndpointPreflightReport(overallStatus: worst, items: items, checkedAt: Date())
    }

    private func probe(
        id: String,
        path: String,
        baseURL: URL,
        apiKey: String?,
        timeout: TimeInterval,
        parseOK: (Data, Int) -> (PreflightStatus, String)
    ) async -> EndpointPreflightItem {
        switch await performGET(baseURL: baseURL, path: path, apiKey: apiKey, timeout: timeout) {
        case .transportError(let ms, let err):
            return EndpointPreflightItem(id: id, path: path, status: .unreachable, latencyMs: ms, detail: Self.redact(err, apiKey: apiKey))
        case .http(let ms, let code, let data):
            if code == 401 || code == 403 {
                return EndpointPreflightItem(id: id, path: path, status: .authError, latencyMs: ms, detail: "HTTP \(code)")
            }
            guard (200...299).contains(code) else {
                return EndpointPreflightItem(id: id, path: path, status: .degraded, latencyMs: ms, detail: Self.httpErrorDetail(code: code, data: data, apiKey: apiKey))
            }
            let (status, detail) = parseOK(data, code)
            return EndpointPreflightItem(id: id, path: path, status: status, latencyMs: ms, detail: detail)
        }
    }

    private enum ProbeResult {
        case http(ms: Int, statusCode: Int, data: Data)
        case transportError(ms: Int, message: String)
    }

    private func performGET(baseURL: URL, path: String, apiKey: String?, timeout: TimeInterval) async -> ProbeResult {
        guard GatewayClient.isAllowedGatewayURL(baseURL),
              var components = URLComponents(url: baseURL, resolvingAgainstBaseURL: false) else {
            return .transportError(ms: 0, message: "Invalid or disallowed gateway URL")
        }
        let cleanBase = components.path.hasSuffix("/") ? String(components.path.dropLast()) : components.path
        components.path = cleanBase + path
        guard let url = components.url, GatewayClient.isAllowedGatewayURL(url) else {
            return .transportError(ms: 0, message: "Invalid gateway URL")
        }
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.timeoutInterval = timeout
        if let apiKey { request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization") }
        let started = ContinuousClock.now
        do {
            let (data, response) = try await urlSession.data(for: request)
            let ms = elapsedMillis(since: started)
            guard let http = response as? HTTPURLResponse else {
                return .transportError(ms: ms, message: "Invalid response")
            }
            return .http(ms: ms, statusCode: http.statusCode, data: data)
        } catch {
            return .transportError(ms: elapsedMillis(since: started), message: error.localizedDescription)
        }
    }

    private func elapsedMillis(since started: ContinuousClock.Instant) -> Int {
        let dur = started.duration(to: .now)
        return max(1, Int(dur.components.seconds * 1000 + dur.components.attoseconds / 1_000_000_000_000_000))
    }

    private static func httpErrorDetail(code: Int, data: Data, apiKey: String?) -> String {
        if let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let msg = ((root["error"] as? [String: Any])?["message"] as? String) ?? (root["error"] as? String) {
            return "HTTP \(code): \(redact(msg, apiKey: apiKey))"
        }
        return "HTTP \(code)"
    }

    private static let cookieHeaderRegex = try! NSRegularExpression(pattern: #"(?i)\b(?:set-)?cookie\s*[:=]\s*[^\"'}\r\n]+"#)
    private static let pairValueRegex = try! NSRegularExpression(pattern: #"(=)([^;\s,}'"]+)"#)
    private static let authHeaderRegex = try! NSRegularExpression(pattern: #"(?i)((?:proxy-)?authorization["']?\s*[:=]\s*["']?(?:(?:bearer|basic|token|digest|apikey)\s+)?)[A-Za-z0-9._\-~+/=]+"#)
    private static let bearerBasicRegex = try! NSRegularExpression(pattern: #"(?i)(\b(?:bearer|basic)\s+)[A-Za-z0-9._\-~+/=]+"#)
    private static let secretFieldRegex = try! NSRegularExpression(pattern: #"(?i)(["']?(?:__Secure-1PSID(?:TS|CC)?|SNlM0e|x-api-key|api[_-]?key|access[_-]?token|refresh[_-]?token|auth[_-]?token|token|secret|password)["']?\s*[:=]\s*["']?)[^\s,;\"'{}]+"#)

    public static func redact(_ raw: String, apiKey: String? = nil) -> String {
        var text = raw
        if text.utf8.contains(0x0D) || text.utf8.contains(0x0A) {
            text = text.replacingOccurrences(of: "\r", with: " ").replacingOccurrences(of: "\n", with: " ")
        }
        if let key = apiKey, key.count >= 4, utf8Contains(text, key) {
            text = text.replacingOccurrences(of: key, with: "[REDACTED]")
        }

        var hasColonOrEquals = false
        var hasB = false
        var hasC = false
        for b in text.utf8 {
            if b == 58 || b == 61 { hasColonOrEquals = true }
            else if b == 66 || b == 98 { hasB = true }
            else if b == 67 || b == 99 { hasC = true }
        }

        if hasColonOrEquals || hasB {
            if hasColonOrEquals && hasC && containsASCIICaseInsensitive(text, "cookie") {
                for match in cookieHeaderRegex.matches(in: text, range: NSRange(text.startIndex..., in: text)).reversed() {
                    guard let swiftRange = Range(match.range, in: text) else { continue }
                    let seg = String(text[swiftRange])
                    let scrubbed = pairValueRegex.stringByReplacingMatches(in: seg, range: NSRange(seg.startIndex..., in: seg), withTemplate: "$1[REDACTED]")
                    text.replaceSubrange(swiftRange, with: scrubbed)
                }
            }
            if hasColonOrEquals && containsASCIICaseInsensitive(text, "authorization") {
                text = authHeaderRegex.stringByReplacingMatches(in: text, range: NSRange(text.startIndex..., in: text), withTemplate: "$1[REDACTED]")
            }
            if hasB && (containsASCIICaseInsensitive(text, "bearer") || containsASCIICaseInsensitive(text, "basic")) {
                text = bearerBasicRegex.stringByReplacingMatches(in: text, range: NSRange(text.startIndex..., in: text), withTemplate: "$1[REDACTED]")
            }
            if hasColonOrEquals {
                text = secretFieldRegex.stringByReplacingMatches(in: text, range: NSRange(text.startIndex..., in: text), withTemplate: "$1[REDACTED]")
            }
        }

        let collapsed = collapseWhitespace(text)
        if collapsed.utf8.count <= 120 { return collapsed }
        return collapsed.count > 120 ? String(collapsed.prefix(120)) + "…" : collapsed
    }

    private static func utf8Contains(_ haystack: String, _ needle: String) -> Bool {
        let h = haystack.utf8, n = needle.utf8
        guard !n.isEmpty, h.count >= n.count else { return false }
        let first = n[n.startIndex]
        var i = h.startIndex
        for _ in 0...(h.count - n.count) {
            if h[i] == first {
                var hi = h.index(after: i), ni = n.index(after: n.startIndex)
                var ok = true
                while ni < n.endIndex {
                    if h[hi] != n[ni] { ok = false; break }
                    hi = h.index(after: hi); ni = n.index(after: ni)
                }
                if ok { return true }
            }
            i = h.index(after: i)
        }
        return false
    }

    private static func containsASCIICaseInsensitive(_ haystack: String, _ lowerNeedle: StaticString) -> Bool {
        let h = haystack.utf8, nCount = lowerNeedle.utf8CodeUnitCount
        guard nCount > 0, h.count >= nCount else { return false }
        return lowerNeedle.withUTF8Buffer { n in
            let first = n[0]
            var i = h.startIndex
            for _ in 0...(h.count - nCount) {
                let hb = h[i]
                if ((hb >= 65 && hb <= 90) ? hb + 32 : hb) == first {
                    var hi = h.index(after: i)
                    var ok = true
                    for j in 1..<nCount {
                        let b = h[hi]
                        if ((b >= 65 && b <= 90) ? b + 32 : b) != n[j] { ok = false; break }
                        hi = h.index(after: hi)
                    }
                    if ok { return true }
                }
                i = h.index(after: i)
            }
            return false
        }
    }

    private static func collapseWhitespace(_ text: String) -> String {
        var needsCollapse = false
        var prevWasSpace = true
        for b in text.utf8 {
            if b == 32 { if prevWasSpace { needsCollapse = true; break }; prevWasSpace = true }
            else if b == 9 || b == 10 || b == 13 { needsCollapse = true; break }
            else { prevWasSpace = false }
        }
        return (!needsCollapse && !prevWasSpace) ? text : text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }
}
