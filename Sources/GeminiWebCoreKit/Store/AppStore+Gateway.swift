import Foundation

@MainActor
extension AppStore {
    private func setTelemetryError(_ message: String, requiresSettings: Bool = true) {
        lastError = message
        lastErrorWasTelemetry = true
        lastErrorRequiresSettings = requiresSettings
    }

    private func clearTelemetryErrorIfNeeded() {
        if lastErrorWasTelemetry {
            lastError = nil
            lastErrorWasTelemetry = false
            lastErrorRequiresSettings = false
        }
    }

    private func handleInvalidGatewayURL(lang: ResolvedStudioLanguage) {
        clearTelemetryState()
        setTelemetryError(lang.text(
            zh: "网关地址无效（必须以 http:// 或 https:// 开头）：\(gatewayBaseURL)",
            en: "Invalid gateway URL (must start with http:// or https://): \(gatewayBaseURL)"
        ))
    }

    public func refreshHealthOnly() async {
        let gen = connectionGeneration
        guard let client = makeClient() else {
            handleInvalidGatewayURL(lang: currentLanguage())
            return
        }
        do {
            let h = try await client.fetchHealth()
            guard gen == connectionGeneration else { return }
            health = h
            isGatewayOnline = true
            lastUpdatedAt = Date()
        } catch {
            guard gen == connectionGeneration else { return }
            clearTelemetryState()
        }
    }

    public func refreshAll() async {
        async let fast: Void = refreshFastTelemetry()
        async let local: Void = refreshModulesAndPermissions()
        async let logs: Void = refreshLogs()
        _ = await (fast, local, logs)
        await refreshQuota()
    }

    public func refreshFastTelemetry() async {
        while isPollingFast {
            pendingFastRefresh = true
            let completed = await withCheckedContinuation { (continuation: CheckedContinuation<Bool, Never>) in
                fastRefreshWaiters.append(continuation)
            }
            if completed || Task.isCancelled {
                return
            }
        }
        isPollingFast = true
        defer {
            isPollingFast = false
            if !fastRefreshWaiters.isEmpty {
                let remaining = fastRefreshWaiters
                fastRefreshWaiters.removeAll()
                for waiter in remaining {
                    waiter.resume(returning: false)
                }
            }
        }

        while true {
            pendingFastRefresh = false
            let cycleWaiters = fastRefreshWaiters
            fastRefreshWaiters.removeAll()

            await performFastTelemetryOnce()

            for waiter in cycleWaiters {
                waiter.resume(returning: true)
            }
            if !pendingFastRefresh || Task.isCancelled {
                break
            }
        }
    }

    private func performFastTelemetryOnce() async {
        let gen = connectionGeneration
        guard let client = makeClient() else {
            let lang = currentLanguage()
            clearTelemetryState()
            lastError = lang.text(
                zh: "网关地址无效（必须以 http:// 或 https:// 开头）：\(gatewayBaseURL)",
                en: "Invalid gateway URL (must start with http:// or https://): \(gatewayBaseURL)"
            )
            lastErrorWasTelemetry = true
            lastErrorRequiresSettings = true
            return
        }
        do {
            let h = try await client.fetchHealth()
            guard gen == connectionGeneration else { return }
            health = h
            isGatewayOnline = true
            lastUpdatedAt = Date()
        } catch {
            guard gen == connectionGeneration else { return }
            clearTelemetryState()
            return
        }

        async let qRes: Result<GatewayQueueSnapshot, Error> = {
            do { return .success(try await client.fetchQueue()) } catch { return .failure(error) }
        }()
        async let cRes: Result<GatewayRuntimeConfig, Error> = {
            do { return .success(try await client.fetchConfig()) } catch { return .failure(error) }
        }()
        async let sRes: Result<GatewayStats, Error> = {
            do { return .success(try await client.fetchStats()) } catch { return .failure(error) }
        }()
        async let rRes: Result<GatewayRequestsResponse, Error> = {
            do { return .success(try await client.fetchRequests(limit: 80)) } catch { return .failure(error) }
        }()

        let (qr, cr, sr, rr) = await (qRes, cRes, sRes, rRes)
        guard gen == connectionGeneration else { return }

        var authFailed = false
        switch qr {
        case .success(let q): queue = q
        case .failure(let e): if Self.isUnauthorized(e) { authFailed = true }
        }
        switch cr {
        case .success(let c): runtimeConfig = c
        case .failure(let e): if Self.isUnauthorized(e) { authFailed = true }
        }
        switch sr {
        case .success(let s): stats = s
        case .failure(let e): if Self.isUnauthorized(e) { authFailed = true }
        }
        switch rr {
        case .success(let r):
            recentRequests = r.requests
            requestsError = nil
        case .failure(let e):
            if Self.isUnauthorized(e) {
                authFailed = true
            } else {
                requestsError = e.localizedDescription
            }
        }

        if authFailed {
            let lang = currentLanguage()
            lastError = lang.text(
                zh: "网关需要 GEMINI_GATEWAY_API_KEY（HTTP 401）。请在「设置与更新」中配置 API 密钥。",
                en: "Gateway requires GEMINI_GATEWAY_API_KEY (HTTP 401). Set API Key in Settings & Updates."
            )
            lastErrorWasTelemetry = true
            lastErrorRequiresSettings = true
        } else if lastErrorWasTelemetry {
            lastError = nil
            lastErrorWasTelemetry = false
            lastErrorRequiresSettings = false
        }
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
        if lastErrorWasTelemetry {
            lastError = nil
            lastErrorWasTelemetry = false
            lastErrorRequiresSettings = false
        }
    }

    static func isUnauthorized(_ error: Error) -> Bool {
        if case GatewayClientError.httpError(let code, _) = error {
            return code == 401
        }
        return false
    }

    public func refreshQuota() async {
        let gen = connectionGeneration
        guard isGatewayOnline, let client = makeClient() else { return }
        do {
            let q = try await client.fetchQuota()
            guard gen == connectionGeneration, isGatewayOnline else { return }
            quota = q
        } catch {
            guard gen == connectionGeneration, isGatewayOnline else { return }
            quota = QuotaSummary(
                ok: false,
                tier: quota?.tier,
                abuseStatus: quota?.abuseStatus,
                buckets: [],
                error: error.localizedDescription
            )
        }
    }

    public func updateGatewayConfig(_ patch: GatewayConfigPatch) async {
        guard !isSavingConfig else { return }
        let gen = connectionGeneration
        guard let client = makeClient() else { return }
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
                lastBanner = lang.text(
                    zh: "已更新网页任务自动批准（启用=\(enabledStr)，优先对话允许=\(prefStr)）。",
                    en: "Updated Web Task Auto-Approval (enabled=\(enabledStr), prefer_conversation_allow=\(prefStr))."
                )
            } else {
                let queueCap = updated.maxQueue.map(String.init) ?? lang.text(zh: "无上限", en: "unbounded")
                lastBanner = lang.text(
                    zh: "已更新网关调度策略（最大并发=\(updated.maxConcurrency)，队列上限=\(queueCap)）。",
                    en: "Updated gateway scheduler (concurrency=\(updated.maxConcurrency), max_queue=\(queueCap))."
                )
            }
            lastError = nil
            lastErrorWasTelemetry = false
            lastErrorRequiresSettings = false
            await refreshFastTelemetry()
        } catch {
            guard gen == connectionGeneration else { return }
            lastError = error.localizedDescription
            lastErrorWasTelemetry = false
            lastErrorRequiresSettings = Self.isUnauthorized(error)
        }
    }

    public func testGatewayConnection(isChinese: Bool = false) async {
        await testGatewayConnection(lang: isChinese ? .zhHans : .en)
    }

    public func testGatewayConnection(lang: ResolvedStudioLanguage) async {
        guard !isTestingGateway else { return }
        let gen = connectionGeneration
        guard let client = makeClient() else {
            lastError = lang.text(
                zh: "网关地址无效（必须以 http:// 或 https:// 开头）：\(gatewayBaseURL)",
                en: "Invalid gateway URL (must start with http:// or https://): \(gatewayBaseURL)"
            )
            lastErrorWasTelemetry = false
            lastErrorRequiresSettings = true
            return
        }
        isTestingGateway = true
        defer { isTestingGateway = false }
        let startedAt = ContinuousClock.now
        do {
            let h = try await client.fetchHealth()
            let models = try await client.fetchModels()
            guard gen == connectionGeneration else { return }
            let elapsed = startedAt.duration(to: .now)
            let ms = max(1, Int(elapsed.components.seconds * 1000 + elapsed.components.attoseconds / 1_000_000_000_000_000))
            health = h
            isGatewayOnline = true
            lastUpdatedAt = Date()
            lastBanner = lang.text(
                zh: "网关连通正常 · \(ms)ms · \(models.count) 个模型就绪 (v\(h.version))",
                en: "Gateway OK · \(ms)ms · \(models.count) models ready (v\(h.version))"
            )
            lastError = nil
            lastErrorWasTelemetry = false
            lastErrorRequiresSettings = false
        } catch {
            guard gen == connectionGeneration else { return }
            lastError = error.localizedDescription
            lastErrorWasTelemetry = false
            lastErrorRequiresSettings = Self.isUnauthorized(error)
        }
    }
}
