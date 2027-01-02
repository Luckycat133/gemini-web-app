import Foundation

@MainActor
extension AppStore {
    func runCoalescedRefresh(
        isRunning: KeyPath<AppStore, Bool>,
        setRunning: ReferenceWritableKeyPath<AppStore, Bool>,
        setPending: ReferenceWritableKeyPath<AppStore, Bool>,
        waitersKeyPath: ReferenceWritableKeyPath<AppStore, [CheckedContinuation<Bool, Never>]>,
        body: @escaping () async -> Void
    ) async {
        while self[keyPath: isRunning] {
            self[keyPath: setPending] = true
            let completed = await withCheckedContinuation { self[keyPath: waitersKeyPath].append($0) }
            if completed || Task.isCancelled { return }
        }
        self[keyPath: setRunning] = true
        defer {
            self[keyPath: setRunning] = false
            let remaining = self[keyPath: waitersKeyPath]
            self[keyPath: waitersKeyPath].removeAll()
            remaining.forEach { $0.resume(returning: false) }
        }
        while true {
            self[keyPath: setPending] = false
            let cycleWaiters = self[keyPath: waitersKeyPath]
            self[keyPath: waitersKeyPath].removeAll()
            await body()
            cycleWaiters.forEach { $0.resume(returning: true) }
            if !self[keyPath: setPending] || Task.isCancelled { break }
        }
    }

    private func withModuleMutation(_ kind: ModuleKind, _ work: () async throws -> Void) async {
        guard !mutatingModules.contains(kind) else { return }
        mutatingModules.insert(kind)
        defer { mutatingModules.remove(kind) }
        do { try await work() } catch { setActionError(error.localizedDescription) }
    }

    public func refreshModulesAndPermissions() async {
        await runCoalescedRefresh(isRunning: \.isRefreshingModules, setRunning: \.isRefreshingModules, setPending: \.pendingModulesRefresh, waitersKeyPath: \.modulesRefreshWaiters) {
            await self.performModulesAndPermissionsOnce()
        }
    }

    private func performModulesAndPermissionsOnce() async {
        let cfgVersion = approverConfigVersion
        let (mgr, permsSvc, cookieSvc, cfgStore) = (moduleManager, permissionsService, cookieService, approverStore)
        async let bgData = Task.detached(priority: .utility) {
            (mgr.detectMCPClients(), permsSvc.snapshot(cookieService: cookieSvc), cfgStore.load())
        }.value
        async let apiStatus = mgr.status(for: .api)
        async let approveStatus = mgr.status(for: .approve)
        async let usingStudioHostTask = mgr.isApproverUsingStudioHostLive()

        let (clients, perms, cfg) = await bgData
        let mcpStatus = await mgr.status(for: .mcp, precomputedMCPClients: clients)
        modules = await [apiStatus, mcpStatus, approveStatus]
        mcpClients = clients
        permissions = perms
        isApproverUsingStudioHost = await usingStudioHostTask
        if cfgVersion == approverConfigVersion { approverConfig = cfg }
        if perms.chromeCookiesReadable && !didEnsureCookieRefreshForFDA {
            didEnsureCookieRefreshForFDA = true
            _ = await moduleManager.ensureCookieRefreshLaunchAgentInstalled()
        }
    }

    public func refreshLogs(source: LogSource? = nil) async {
        let tailer = logTailer
        await runCoalescedRefresh(isRunning: \.isRefreshingLogs, setRunning: \.isRefreshingLogs, setPending: \.pendingLogsRefresh, waitersKeyPath: \.logsRefreshWaiters) {
            if let target = source ?? (self.isViewingLogs ? self.activeLogSource : nil) {
                let entries = await Task.detached(priority: .utility) { tailer.tail(source: target, maxLines: 200) }.value
                if target == .gateway { self.gatewayLogs = entries } else { self.approverLogs = entries }
            } else {
                let (gw, ap) = await Task.detached(priority: .utility) {
                    (tailer.tail(source: .gateway, maxLines: 200), tailer.tail(source: .approver, maxLines: 200))
                }.value
                self.gatewayLogs = gw
                self.approverLogs = ap
            }
        }
    }

    public func performModuleAction(_ kind: ModuleKind, action: ModuleAction) async {
        await withModuleMutation(kind) {
            let msg = try await moduleManager.perform(kind, action: action)
            if kind == .api && (action == .install || action == .start || action == .restart) {
                _ = await moduleManager.ensureCookieRefreshLaunchAgentInstalled()
            }
            setActionSuccess(msg, autoDismiss: true)
            await refreshModulesAndPermissions()
            if kind == .api || kind == .approve {
                try? await Task.sleep(for: .milliseconds(800))
                await refreshFastTelemetry()
            }
        }
    }

    public func toggleMCPClient(_ client: MCPClientRegistration) async {
        await withModuleMutation(.mcp) {
            let msg = client.registered ? try moduleManager.unregisterMCPClient(id: client.id) : try moduleManager.registerMCPClient(id: client.id)
            setActionSuccess(msg, autoDismiss: true)
            await refreshModulesAndPermissions()
        }
    }

    public func registerCustomMCPConfig(path: String) async {
        await withModuleMutation(.mcp) {
            setActionSuccess(try moduleManager.registerMCPAtCustomPath(path), autoDismiss: true)
            await refreshModulesAndPermissions()
        }
    }

    public func migrateApproverToStudioHost() async {
        guard let plist = moduleManager.plistURL(for: .approve), FileManager.default.fileExists(atPath: plist.path) else {
            isApproverUsingStudioHost = await moduleManager.isApproverUsingStudioHostLive()
            return
        }
        await withModuleMutation(.approve) {
            try moduleManager.writeLaunchAgentPlist(for: .approve, to: plist)
            let state = await moduleManager.status(for: .approve).state
            if state == .running || state == .stopped { _ = try await moduleManager.reloadLaunchAgent(for: .approve) }
            isApproverUsingStudioHost = await moduleManager.isApproverUsingStudioHostLive()
            setActionSuccess(currentLanguage().text(
                zh: "自动批准器已切换至 Studio 原生托管模式（backend=native，无需 cua-driver）。",
                en: "Auto-Approver switched to native Studio host mode (backend=native, no cua-driver required)."
            ))
            await refreshModulesAndPermissions()
        }
    }

    public func saveApproverConfig(_ config: ApproverConfig, restartIfRunning: Bool = true) async {
        await withModuleMutation(.approve) {
            try approverStore.save(config)
            approverConfigVersion &+= 1
            approverConfig = config
            let lang = currentLanguage()
            if restartIfRunning, modules.first(where: { $0.kind == .approve })?.state == .running {
                _ = try await moduleManager.perform(.approve, action: .restart)
                setActionSuccess(lang.text(zh: "已保存自动批准器配置并重启服务。", en: "Saved Auto-Approver config and restarted service."))
            } else {
                setActionSuccess(lang.text(zh: "已保存自动批准器配置。", en: "Saved Auto-Approver config."))
            }
            await refreshModulesAndPermissions()
        }
    }

    public func refreshCookiesNow() async {
        guard !isRefreshingCookies else { return }
        isRefreshingCookies = true
        defer { isRefreshingCookies = false }
        let status = await cookieService.runOnce(mode: "interactive")
        let lang = currentLanguage()
        if status.ok {
            setActionSuccess(status.verified == true
                ? lang.text(zh: "浏览器 Cookie 已刷新并校验通过。", en: "Browser cookies refreshed and verified.")
                : lang.text(zh: "浏览器 Cookie 已刷新（未能校验缓存更新时间戳）。", en: "Browser cookies refreshed (cache freshness could not be verified)."))
        } else {
            let reason = status.error ?? lang.text(zh: "未知错误", en: "unknown error")
            setActionError(lang.text(zh: "Cookie 刷新失败：\(reason)", en: "Cookie refresh failed: \(reason)"))
        }
        await refreshModulesAndPermissions()
        await refreshFastTelemetry()
        await refreshQuota()
    }

    public func installModuleCLI(_ kind: ModuleKind) async {
        await withModuleMutation(kind) { setActionSuccess(try await moduleManager.installOrUpgradeCLI(kind: kind)) }
        await refreshModulesAndPermissions()
    }

    public func mcpConfigSnippet() -> String { moduleManager.mcpConfigSnippet() }
}
