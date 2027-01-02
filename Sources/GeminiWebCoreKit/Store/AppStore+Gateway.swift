import Foundation

@MainActor
extension AppStore {
    private func setTelemetryError(_ message: String, requiresSettings: Bool = true) {
        lastError = message
        lastErrorWasTelemetry = true
        lastErrorRequiresSettings = requiresSettings
    }

    private func unauthorizedMessage(lang: ResolvedStudioLanguage) -> String {
        lang.text(
            zh: "网关需要 GEMINI_GATEWAY_API_KEY（HTTP 401）。请在「设置与更新」中配置 API 密钥。",
            en: "Gateway requires GEMINI_GATEWAY_API_KEY (HTTP 401). Set API Key in Settings & Updates."
        )
    }

    func invalidGatewayURLMessage(lang: ResolvedStudioLanguage) -> String {
        lang.text(
            zh: "网关地址无效（必须以 http:// 或 https:// 开头）：\(gatewayBaseURL)",
            en: "Invalid gateway URL (must start with http:// or https://): \(gatewayBaseURL)"
        )
    }

    private func captureResult<T: Sendable>(_ work: () async throws -> T) async -> Result<T, Error> {
        do { return .success(try await work()) } catch { return .failure(error) }
    }

    private func fetchOnlineHealth(client: GatewayClient, gen: UInt64) async -> Bool {
        do {
            let h = try await client.fetchHealth()
            guard gen == connectionGeneration else { return false }
            health = h
            isGatewayOnline = true
            lastUpdatedAt = Date()
            return true
        } catch {
            if gen == connectionGeneration { clearTelemetryState() }
            return false
        }
    }

    public func refreshHealthOnly() async {
        let gen = connectionGeneration
        guard let client = makeClient() else {
            clearTelemetryState()
            setTelemetryError(invalidGatewayURLMessage(lang: currentLanguage()))
            return
        }
        _ = await fetchOnlineHealth(client: client, gen: gen)
    }

    public func refreshAll() async {
        async let fast: Void = refreshFastTelemetry()
        async let cfg: Void = refreshRuntimeConfig()
        async let local: Void = refreshModulesAndPermissions()
        async let logs: Void = refreshLogs()
        async let mcp: Void = refreshMCPMonitor()
        _ = await (fast, cfg, local, logs, mcp)
        await refreshQuota()
    }

    public func refreshRuntimeConfig() async {
        let gen = connectionGeneration
        guard let client = makeClient() else { return }
        do {
            let cfg = try await client.fetchConfig()
            if gen == connectionGeneration { runtimeConfig = cfg }
        } catch {
            if gen == connectionGeneration, Self.isUnauthorized(error) { setTelemetryError(unauthorizedMessage(lang: currentLanguage())) }
        }
    }

    public func refreshMenuBarTelemetry() async {
        let gen = connectionGeneration
        guard let client = makeClient() else {
            clearTelemetryState()
            setTelemetryError(invalidGatewayURLMessage(lang: currentLanguage()))
            return
        }
        guard await fetchOnlineHealth(client: client, gen: gen) else { return }
        async let qRes = captureResult { try await client.fetchQueue() }
        async let sRes = captureResult { try await client.fetchStats() }
        let (qr, sr) = await (qRes, sRes)
        guard gen == connectionGeneration else { return }
        if case .success(let q) = qr { queue = q }
        if case .success(let s) = sr { stats = s }
        lastUpdatedAt = Date()
    }

    public func refreshFastTelemetry() async {
        await runCoalescedRefresh(isRunning: \.isPollingFast, setRunning: \.isPollingFast, setPending: \.pendingFastRefresh, waitersKeyPath: \.fastRefreshWaiters) {
            await self.performFastTelemetryOnce()
        }
    }

    private func performFastTelemetryOnce() async {
        let gen = connectionGeneration
        guard let client = makeClient() else {
            clearTelemetryState()
            setTelemetryError(invalidGatewayURLMessage(lang: currentLanguage()))
            return
        }
        guard await fetchOnlineHealth(client: client, gen: gen) else { return }

        async let qRes = captureResult { try await client.fetchQueue() }
        async let cRes: Result<GatewayRuntimeConfig, Error>? = runtimeConfig == nil ? await captureResult { try await client.fetchConfig() } : nil
        async let sRes = captureResult { try await client.fetchStats() }
        async let rRes = captureResult { try await client.fetchRequests(limit: 80) }
        let (qr, cr, sr, rr) = await (qRes, cRes, sRes, rRes)
        guard gen == connectionGeneration else { return }

        var authFailed = false
        switch qr { case .success(let q): queue = q; case .failure(let e): authFailed = authFailed || Self.isUnauthorized(e) }
        if let cr { switch cr { case .success(let c): runtimeConfig = c; case .failure(let e): authFailed = authFailed || Self.isUnauthorized(e) } }
        switch sr { case .success(let s): stats = s; case .failure(let e): authFailed = authFailed || Self.isUnauthorized(e) }
        switch rr {
        case .success(let r):
            recentRequests = r.requests
            requestsError = nil
        case .failure(let e):
            if Self.isUnauthorized(e) { authFailed = true } else { requestsError = e.localizedDescription }
        }
        if authFailed { setTelemetryError(unauthorizedMessage(lang: currentLanguage())) }
        else if lastErrorWasTelemetry { clearError() }
        lastUpdatedAt = Date()
    }

    func clearTelemetryState() {
        isGatewayOnline = false
        health = nil
        queue = nil
        runtimeConfig = nil
        stats = nil
        recentRequests = []
        requestsError = nil
        quota = nil
        mcpMonitor = nil
        endpointPreflight = nil
        if lastErrorWasTelemetry { clearError() }
    }

    static func isUnauthorized(_ error: Error) -> Bool {
        if case GatewayClientError.httpError(let code, _) = error { return code == 401 }
        return false
    }

    public func refreshQuota() async {
        let gen = connectionGeneration
        guard isGatewayOnline, let client = makeClient() else { return }
        do {
            let q = try await client.fetchQuota()
            if gen == connectionGeneration, isGatewayOnline { quota = q }
        } catch {
            if gen == connectionGeneration, isGatewayOnline {
                quota = QuotaSummary(ok: false, tier: quota?.tier, abuseStatus: quota?.abuseStatus, buckets: [], error: error.localizedDescription)
            }
        }
    }

    public func updateGatewayConfig(_ patch: GatewayConfigPatch) async {
        guard !isSavingConfig, let client = makeClient() else { return }
        let gen = connectionGeneration
        isSavingConfig = true
        defer { isSavingConfig = false }
        do {
            let updated = try await client.patchConfig(patch)
            guard gen == connectionGeneration else { return }
            runtimeConfig = updated
            let lang = currentLanguage()
            if patch.webTaskApprovalsEnabled != nil || patch.taskPreferConversationAllow != nil {
                let enabledStr = updated.webTaskApprovalsEnabled ? lang.text(zh: "已开", en: "on") : lang.text(zh: "已关", en: "off")
                let prefStr = (updated.taskPreferConversationAllow ?? true) ? lang.text(zh: "已开", en: "on") : lang.text(zh: "已关", en: "off")
                setActionSuccess(lang.text(
                    zh: "已更新网页任务自动批准（启用=\(enabledStr)，优先对话允许=\(prefStr)）。",
                    en: "Updated Web Task Auto-Approval (enabled=\(enabledStr), prefer_conversation_allow=\(prefStr))."
                ))
            } else {
                let queueCap = updated.maxQueue.map(String.init) ?? lang.text(zh: "无上限", en: "unbounded")
                setActionSuccess(lang.text(
                    zh: "已更新网关调度策略（最大并发=\(updated.maxConcurrency)，队列上限=\(queueCap)）。",
                    en: "Updated gateway scheduler (concurrency=\(updated.maxConcurrency), max_queue=\(queueCap))."
                ))
            }
            await refreshFastTelemetry()
        } catch {
            if gen == connectionGeneration { setActionError(error.localizedDescription, requiresSettings: Self.isUnauthorized(error)) }
        }
    }

    public func testGatewayConnection(isChinese: Bool = false) async {
        await testGatewayConnection(lang: isChinese ? .zhHans : .en)
    }

    public func testGatewayConnection(lang: ResolvedStudioLanguage) async {
        guard !isTestingGateway else { return }
        let gen = connectionGeneration
        guard let client = makeClient() else {
            setActionError(invalidGatewayURLMessage(lang: lang), requiresSettings: true)
            return
        }
        isTestingGateway = true
        defer { isTestingGateway = false }
        let startedAt = ContinuousClock.now
        do {
            let h = try await client.fetchHealth()
            let models = try await client.fetchModels()
            guard gen == connectionGeneration else { return }
            let dur = startedAt.duration(to: .now)
            let ms = max(1, Int(dur.components.seconds * 1000 + dur.components.attoseconds / 1_000_000_000_000_000))
            health = h
            isGatewayOnline = true
            lastUpdatedAt = Date()
            setActionSuccess(lang.text(
                zh: "网关连通正常 · \(ms)ms · \(models.count) 个模型就绪 (v\(h.version))",
                en: "Gateway OK · \(ms)ms · \(models.count) models ready (v\(h.version))"
            ))
        } catch {
            if gen == connectionGeneration { setActionError(error.localizedDescription, requiresSettings: Self.isUnauthorized(error)) }
        }
    }
}
