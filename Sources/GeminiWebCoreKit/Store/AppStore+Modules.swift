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
            let completed = await withCheckedContinuation { (continuation: CheckedContinuation<Bool, Never>) in
                self[keyPath: waitersKeyPath].append(continuation)
            }
            if completed || Task.isCancelled {
                return
            }
        }
        self[keyPath: setRunning] = true
        defer {
            self[keyPath: setRunning] = false
            let remaining = self[keyPath: waitersKeyPath]
            if !remaining.isEmpty {
                self[keyPath: waitersKeyPath].removeAll()
                for waiter in remaining {
                    waiter.resume(returning: false)
                }
            }
        }

        while true {
            self[keyPath: setPending] = false
            let cycleWaiters = self[keyPath: waitersKeyPath]
            self[keyPath: waitersKeyPath].removeAll()

            await body()

            for waiter in cycleWaiters {
                waiter.resume(returning: true)
            }
            if !self[keyPath: setPending] || Task.isCancelled {
                break
            }
        }
    }

    public func refreshModulesAndPermissions() async {
        await runCoalescedRefresh(
            isRunning: \.isRefreshingModules,
            setRunning: \.isRefreshingModules,
            setPending: \.pendingModulesRefresh,
            waitersKeyPath: \.modulesRefreshWaiters
        ) {
            await self.performModulesAndPermissionsOnce()
        }
    }

    private func performModulesAndPermissionsOnce() async {
        let cfgVersion = approverConfigVersion
        let mgr = moduleManager
        let permsSvc = permissionsService
        let cookieSvc = cookieService
        let cfgStore = approverStore
        async let bgData = Task.detached(priority: .utility) {
            (
                mgr.detectMCPClients(),
                permsSvc.snapshot(cookieService: cookieSvc),
                cfgStore.load()
            )
        }.value
        async let apiStatus = mgr.status(for: .api)
        async let approveStatus = mgr.status(for: .approve)
        async let usingStudioHostTask = mgr.isApproverUsingStudioHostLive()

        let (clients, perms, cfg) = await bgData
        let mcpStatus = await mgr.status(for: .mcp, precomputedMCPClients: clients)
        let mods = await [apiStatus, mcpStatus, approveStatus]
        let usingStudioHost = await usingStudioHostTask
        let fdaGranted = perms.chromeCookiesReadable
        let shouldEnsureCookieRefresh = fdaGranted && !didEnsureCookieRefreshForFDA
        modules = mods
        mcpClients = clients
        permissions = perms
        isApproverUsingStudioHost = usingStudioHost
        if cfgVersion == approverConfigVersion {
            approverConfig = cfg
        }
        if shouldEnsureCookieRefresh {
            didEnsureCookieRefreshForFDA = true
            _ = await moduleManager.ensureCookieRefreshLaunchAgentInstalled()
        }
    }

    public func refreshLogs(source: LogSource? = nil) async {
        let tailer = logTailer
        await runCoalescedRefresh(
            isRunning: \.isRefreshingLogs,
            setRunning: \.isRefreshingLogs,
            setPending: \.pendingLogsRefresh,
            waitersKeyPath: \.logsRefreshWaiters
        ) {
            let targetSource = source ?? (self.isViewingLogs ? self.activeLogSource : nil)
            if let targetSource {
                let entries = await Task.detached(priority: .utility) {
                    tailer.tail(source: targetSource, maxLines: 200)
                }.value
                switch targetSource {
                case .gateway: self.gatewayLogs = entries
                case .approver: self.approverLogs = entries
                }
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
        guard !mutatingModules.contains(kind) else { return }
        mutatingModules.insert(kind)
        defer { mutatingModules.remove(kind) }
        do {
            let msg = try await moduleManager.perform(kind, action: action)
            if kind == .api && (action == .install || action == .start || action == .restart) {
                _ = await moduleManager.ensureCookieRefreshLaunchAgentInstalled()
            }
            showBanner(msg)
            lastError = nil
            lastErrorWasTelemetry = false
            lastErrorRequiresSettings = false
            await refreshModulesAndPermissions()
            if kind == .api || kind == .approve {
                try? await Task.sleep(for: .milliseconds(800))
                await refreshFastTelemetry()
            }
        } catch {
            lastError = error.localizedDescription
            lastErrorWasTelemetry = false
            lastErrorRequiresSettings = false
        }
    }

    public func toggleMCPClient(_ client: MCPClientRegistration) async {
        guard !mutatingModules.contains(.mcp) else { return }
        mutatingModules.insert(.mcp)
        defer { mutatingModules.remove(.mcp) }
        do {
            let msg = client.registered
                ? try moduleManager.unregisterMCPClient(id: client.id)
                : try moduleManager.registerMCPClient(id: client.id)
            showBanner(msg)
            lastError = nil
            lastErrorWasTelemetry = false
            lastErrorRequiresSettings = false
            await refreshModulesAndPermissions()
        } catch {
            lastError = error.localizedDescription
            lastErrorWasTelemetry = false
            lastErrorRequiresSettings = false
        }
    }

    public func registerCustomMCPConfig(path: String) async {
        guard !mutatingModules.contains(.mcp) else { return }
        mutatingModules.insert(.mcp)
        defer { mutatingModules.remove(.mcp) }
        do {
            let msg = try moduleManager.registerMCPAtCustomPath(path)
            showBanner(msg)
            lastError = nil
            lastErrorWasTelemetry = false
            lastErrorRequiresSettings = false
            await refreshModulesAndPermissions()
        } catch {
            lastError = error.localizedDescription
            lastErrorWasTelemetry = false
            lastErrorRequiresSettings = false
        }
    }

    public func migrateApproverToStudioHost() async {
        guard !mutatingModules.contains(.approve) else { return }
        guard let plist = moduleManager.plistURL(for: .approve),
              FileManager.default.fileExists(atPath: plist.path)
        else {
            isApproverUsingStudioHost = await moduleManager.isApproverUsingStudioHostLive()
            return
        }

        mutatingModules.insert(.approve)
        defer { mutatingModules.remove(.approve) }

        do {
            try moduleManager.writeLaunchAgentPlist(for: .approve, to: plist)
            let approveStatus = await moduleManager.status(for: .approve)
            if approveStatus.state == .running || approveStatus.state == .stopped {
                _ = try await moduleManager.reloadLaunchAgent(for: .approve)
            }
            isApproverUsingStudioHost = await moduleManager.isApproverUsingStudioHostLive()
            let lang = currentLanguage()
            lastBanner = lang.text(
                zh: "自动批准器已切换至 Studio 原生托管模式（backend=native，无需 cua-driver）。",
                en: "Auto-Approver switched to native Studio host mode (backend=native, no cua-driver required)."
            )
            lastError = nil
            lastErrorWasTelemetry = false
            lastErrorRequiresSettings = false
            await refreshModulesAndPermissions()
        } catch {
            lastError = error.localizedDescription
            lastErrorWasTelemetry = false
            lastErrorRequiresSettings = false
        }
    }

    public func saveApproverConfig(_ config: ApproverConfig, restartIfRunning: Bool = true) async {
        guard !mutatingModules.contains(.approve) else { return }
        mutatingModules.insert(.approve)
        defer { mutatingModules.remove(.approve) }
        do {
            try approverStore.save(config)
            approverConfigVersion &+= 1
            approverConfig = config
            let lang = currentLanguage()
            if restartIfRunning,
               modules.first(where: { $0.kind == .approve })?.state == .running {
                _ = try await moduleManager.perform(.approve, action: .restart)
                lastBanner = lang.text(
                    zh: "已保存自动批准器配置并重启服务。",
                    en: "Saved Auto-Approver config and restarted service."
                )
            } else {
                lastBanner = lang.text(
                    zh: "已保存自动批准器配置。",
                    en: "Saved Auto-Approver config."
                )
            }
            lastError = nil
            lastErrorWasTelemetry = false
            lastErrorRequiresSettings = false
            await refreshModulesAndPermissions()
        } catch {
            lastError = error.localizedDescription
            lastErrorWasTelemetry = false
            lastErrorRequiresSettings = false
        }
    }

    public func refreshCookiesNow() async {
        guard !isRefreshingCookies else { return }
        isRefreshingCookies = true
        defer { isRefreshingCookies = false }
        let status = await cookieService.runOnce(mode: "interactive")
        let lang = currentLanguage()
        if status.ok {
            lastBanner = (status.verified == true)
                ? lang.text(zh: "浏览器 Cookie 已刷新并校验通过。", en: "Browser cookies refreshed and verified.")
                : lang.text(zh: "浏览器 Cookie 已刷新（未能校验缓存更新时间戳）。", en: "Browser cookies refreshed (cache freshness could not be verified).")
            lastError = nil
            lastErrorWasTelemetry = false
            lastErrorRequiresSettings = false
        } else {
            let reason = status.error ?? lang.text(zh: "未知错误", en: "unknown error")
            lastError = lang.text(zh: "Cookie 刷新失败：\(reason)", en: "Cookie refresh failed: \(reason)")
            lastErrorWasTelemetry = false
            lastErrorRequiresSettings = false
        }
        await refreshModulesAndPermissions()
        await refreshFastTelemetry()
        await refreshQuota()
    }

    public func installModuleCLI(_ kind: ModuleKind) async {
        guard !mutatingModules.contains(kind) else { return }
        mutatingModules.insert(kind)
        defer { mutatingModules.remove(kind) }
        do {
            let msg = try await moduleManager.installOrUpgradeCLI(kind: kind)
            lastBanner = msg
            lastError = nil
            lastErrorRequiresSettings = false
        } catch {
            lastError = error.localizedDescription
            lastErrorWasTelemetry = false
            lastErrorRequiresSettings = false
        }
        await refreshModulesAndPermissions()
    }

    public func mcpConfigSnippet() -> String {
        moduleManager.mcpConfigSnippet()
    }
}
