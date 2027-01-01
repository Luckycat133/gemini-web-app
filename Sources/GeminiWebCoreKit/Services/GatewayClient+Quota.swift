import Foundation

extension GatewayClient {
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

    static func parseInt(_ value: Any?) -> Int? {
        guard let num = value as? NSNumber else { return nil }
        if CFGetTypeID(num) == CFBooleanGetTypeID() { return nil }
        return num.intValue
    }

    static func parseDouble(_ value: Any?) -> Double? {
        guard let num = value as? NSNumber else { return nil }
        if CFGetTypeID(num) == CFBooleanGetTypeID() { return nil }
        return num.doubleValue
    }
}
