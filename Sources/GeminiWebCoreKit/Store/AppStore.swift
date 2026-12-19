import Foundation
import Observation

@MainActor
@Observable
public final class AppStore {
    private static let baseURLDefaultsKey = "gemini_web_studio.gateway_base_url"
    public static let firstRunNoticeDismissedKey = "geminiStudioFirstRunNoticeDismissedV1"

    public var firstRunNoticeDismissed: Bool {
        didSet {
            userDefaults.set(firstRunNoticeDismissed, forKey: Self.firstRunNoticeDismissedKey)
        }
    }

    public var gatewayBaseURL: String {
        didSet {
            let trimmed = gatewayBaseURL.trimmingCharacters(in: .whitespacesAndNewlines)
            if Self.isValidGatewayURL(trimmed) {
                userDefaults.set(trimmed, forKey: Self.baseURLDefaultsKey)
            }
            if gatewayBaseURL != oldValue {
                connectionGeneration &+= 1
                clearTelemetryState()
            }
        }
    }
    public var apiKey: String = "" {
        didSet {
            connectionGeneration &+= 1
        }
    }
    public var isGatewayOnline: Bool = false
    public private(set) var isForegroundActive: Bool = true
    public private(set) var isViewingLogs: Bool = false
    public var health: GatewayHealth?
    public var queue: GatewayQueueSnapshot?
    public var runtimeConfig: GatewayRuntimeConfig?
    public var stats: GatewayStats?
    public var recentRequests: [GatewayRequestRecord] = []
    public var quota: QuotaSummary?
    public var modules: [ModuleStatus] = []
    public var mcpClients: [MCPClientRegistration] = []
    public var approverConfig: ApproverConfig = ApproverConfig()
    public var isApproverUsingStudioHost: Bool = false
    public var permissions: PermissionsSnapshot?
    public var gatewayLogs: [ParsedLogEntry] = []
    public var approverLogs: [ParsedLogEntry] = []
    public var isRefreshingCookies: Bool = false
    public var isTestingGateway: Bool = false
    public var launchAtLoginEnabled: Bool = false
    public var mutatingModules: Set<ModuleKind> = []
    public var isSavingConfig: Bool = false
    public var updateStatus: AppUpdateStatus?
    public var isCheckingUpdates: Bool = false
    public var isUpdatingApp: Bool = false
    public var updateStageText: String?
    public var updateProgress: Double?
    public var lastError: String?
    public private(set) var lastErrorRequiresSettings: Bool = false
    public var lastBanner: String?
    public var lastUpdatedAt: Date?

    private let moduleManager: ModuleManager
    private let approverStore: ApproverConfigStore
    private let cookieService: CookieRefreshService
    private let permissionsService: PermissionsService
    private let launchAtLoginService: any LaunchAtLoginControlling
    private let logTailer: LogTailer
    private let updateService: UpdateService
    private let urlSession: URLSession
    private let userDefaults: UserDefaults

    private var fastPollTask: Task<Void, Never>?
    private var slowPollTask: Task<Void, Never>?
    private var isPollingFast: Bool = false
    private var pendingFastRefresh: Bool = false
    private var fastRefreshWaiters: [CheckedContinuation<Bool, Never>] = []
    private var isRefreshingModules: Bool = false
    private var pendingModulesRefresh: Bool = false
    private var modulesRefreshWaiters: [CheckedContinuation<Bool, Never>] = []
    private var connectionGeneration: UInt64 = 0
    private var approverConfigVersion: UInt64 = 0
    private var lastErrorWasTelemetry: Bool = false

    private func currentLanguage() -> ResolvedStudioLanguage {
        let raw = userDefaults.string(forKey: "geminiStudioLanguage")
            ?? UserDefaults.standard.string(forKey: "geminiStudioLanguage")
            ?? ""
        return (AppLanguageMode(rawValue: raw) ?? .system).resolved()
    }

    public nonisolated static func validatedGatewayURL(_ raw: String) -> URL? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let components = URLComponents(string: trimmed),
              let scheme = components.scheme?.lowercased(),
              (scheme == "http" || scheme == "https"),
              let host = components.host, !host.isEmpty,
              let url = components.url
        else {
            return nil
        }
        return url
    }

    public nonisolated static func isValidGatewayURL(_ raw: String) -> Bool {
        validatedGatewayURL(raw) != nil
    }

    public init(
        moduleManager: ModuleManager = ModuleManager(),
        approverStore: ApproverConfigStore = ApproverConfigStore(),
        cookieService: CookieRefreshService = CookieRefreshService(),
        permissionsService: PermissionsService = PermissionsService(),
        launchAtLoginService: any LaunchAtLoginControlling = LaunchAtLoginService(),
        logTailer: LogTailer = LogTailer(),
        updateService: UpdateService = UpdateService(),
        urlSession: URLSession = .shared,
        userDefaults: UserDefaults = .standard
    ) {
        self.userDefaults = userDefaults
        self.firstRunNoticeDismissed = userDefaults.bool(forKey: Self.firstRunNoticeDismissedKey)
        let savedURL = userDefaults.string(forKey: Self.baseURLDefaultsKey)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if let savedURL, Self.isValidGatewayURL(savedURL) {
            self.gatewayBaseURL = savedURL
        } else {
            self.gatewayBaseURL = "http://127.0.0.1:18090"
        }
        self.moduleManager = moduleManager
        self.approverStore = approverStore
        self.cookieService = cookieService
        self.permissionsService = permissionsService
        self.launchAtLoginService = launchAtLoginService
        self.logTailer = logTailer
        self.updateService = updateService
        self.urlSession = urlSession
        self.approverConfig = approverStore.load()
        self.launchAtLoginEnabled = launchAtLoginService.isEnabled()
    }

    private func makeClient() -> GatewayClient? {
        guard let url = Self.validatedGatewayURL(gatewayBaseURL) else { return nil }
        return GatewayClient(baseURL: url, apiKey: apiKey.isEmpty ? nil : apiKey, session: urlSession)
    }

    public func startPolling() {
        guard fastPollTask == nil else { return }
        fastPollTask = Task { [weak self] in
            guard let self else { return }
            await self.refreshAll()
            while !Task.isCancelled {
                let interval: Duration = self.isForegroundActive ? .milliseconds(2500) : .seconds(12)
                try? await Task.sleep(for: interval)
                if Task.isCancelled { break }
                if self.isForegroundActive {
                    await self.refreshFastTelemetry()
                } else {
                    await self.refreshHealthOnly()
                }
            }
        }
        slowPollTask = Task { [weak self] in
            guard let self else { return }
            await self.checkForUpdates(silent: true)
            var slowTick: UInt64 = 0
            while !Task.isCancelled {
                let interval: Duration = self.isForegroundActive ? .seconds(15) : .seconds(60)
                try? await Task.sleep(for: interval)
                if Task.isCancelled { break }
                slowTick &+= 1
                if self.isForegroundActive {
                    await self.refreshQuota()
                    if self.isViewingLogs {
                        await self.refreshLogs()
                    }
                    if slowTick % 2 == 0 {
                        await self.refreshModulesAndPermissions()
                    }
                } else {
                    await self.refreshQuota()
                }
            }
        }
    }

    public func stopPolling() {
        fastPollTask?.cancel()
        fastPollTask = nil
        slowPollTask?.cancel()
        slowPollTask = nil
    }

    public func setForegroundActive(_ active: Bool) {
        let wasInactive = !isForegroundActive
        isForegroundActive = active
        if active && wasInactive {
            Task { await self.refreshAll() }
        }
    }

    public func setViewingLogs(_ viewing: Bool) {
        let wasNotViewing = !isViewingLogs
        isViewingLogs = viewing
        if viewing && wasNotViewing {
            Task { await self.refreshLogs() }
        }
    }

    public func refreshHealthOnly() async {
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
        case .success(let r): recentRequests = r.requests
        case .failure(let e): if Self.isUnauthorized(e) { authFailed = true }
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

    private func clearTelemetryState() {
        isGatewayOnline = false
        health = nil
        queue = nil
        runtimeConfig = nil
        stats = nil
        recentRequests = []
        quota = nil
        if lastErrorWasTelemetry {
            lastError = nil
            lastErrorWasTelemetry = false
            lastErrorRequiresSettings = false
        }
    }

    private static func isUnauthorized(_ error: Error) -> Bool {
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

    public func refreshModulesAndPermissions() async {
        while isRefreshingModules {
            pendingModulesRefresh = true
            let completed = await withCheckedContinuation { (continuation: CheckedContinuation<Bool, Never>) in
                modulesRefreshWaiters.append(continuation)
            }
            if completed || Task.isCancelled {
                return
            }
        }
        isRefreshingModules = true
        defer {
            isRefreshingModules = false
            if !modulesRefreshWaiters.isEmpty {
                let remaining = modulesRefreshWaiters
                modulesRefreshWaiters.removeAll()
                for waiter in remaining {
                    waiter.resume(returning: false)
                }
            }
        }

        while true {
            pendingModulesRefresh = false
            let cycleWaiters = modulesRefreshWaiters
            modulesRefreshWaiters.removeAll()

            await performModulesAndPermissionsOnce()

            for waiter in cycleWaiters {
                waiter.resume(returning: true)
            }
            if !pendingModulesRefresh || Task.isCancelled {
                break
            }
        }
    }

    private func performModulesAndPermissionsOnce() async {
        let cfgVersion = approverConfigVersion
        let mods = await moduleManager.statusAll()
        let mgr = moduleManager
        let permsSvc = permissionsService
        let cookieSvc = cookieService
        let cfgStore = approverStore
        let (clients, perms, cfg) = await Task.detached(priority: .utility) {
            (
                mgr.detectMCPClients(),
                permsSvc.snapshot(cookieService: cookieSvc),
                cfgStore.load()
            )
        }.value
        let usingStudioHost = await moduleManager.isApproverUsingStudioHostLive()
        modules = mods
        mcpClients = clients
        permissions = perms
        isApproverUsingStudioHost = usingStudioHost
        if cfgVersion == approverConfigVersion {
            approverConfig = cfg
        }
    }

    public func refreshLogs() async {
        let tailer = logTailer
        let (gw, ap) = await Task.detached(priority: .utility) {
            (tailer.tail(source: .gateway, maxLines: 200), tailer.tail(source: .approver, maxLines: 200))
        }.value
        gatewayLogs = gw
        approverLogs = ap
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

    public func performModuleAction(_ kind: ModuleKind, action: ModuleAction) async {
        guard !mutatingModules.contains(kind) else { return }
        mutatingModules.insert(kind)
        defer { mutatingModules.remove(kind) }
        do {
            let msg = try await moduleManager.perform(kind, action: action)
            lastBanner = msg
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

    public func openAccessibilitySettings() {
        permissionsService.openAccessibilitySettings()
    }

    public func openFullDiskAccessSettings() {
        permissionsService.openFullDiskAccessSettings()
    }

    public func openPermissionSettings(for kind: PermissionGuideKind) {
        permissionsService.openSettings(for: kind)
    }

    public func isPermissionGranted(_ kind: PermissionGuideKind) -> Bool {
        permissionsService.isGranted(kind)
    }

    public func resolvedAppBundleURL() -> URL {
        permissionsService.resolvedAppBundleURL()
    }

    public func dismissFirstRunNotice() {
        firstRunNoticeDismissed = true
    }

    public func refreshLaunchAtLoginState() {
        launchAtLoginEnabled = launchAtLoginService.isEnabled()
    }

    public func setLaunchAtLogin(_ enabled: Bool, isChinese: Bool = false) {
        setLaunchAtLogin(enabled, lang: isChinese ? .zhHans : .en)
    }

    public func setLaunchAtLogin(_ enabled: Bool, lang: ResolvedStudioLanguage) {
        do {
            try launchAtLoginService.setEnabled(enabled)
            launchAtLoginEnabled = launchAtLoginService.isEnabled()
            if enabled {
                lastBanner = lang.text(
                    zh: "已启用开机自动启动（登录时将在菜单栏就绪）。",
                    en: "Launch at Login enabled (Studio will start in the menu bar after reboot)."
                )
            } else {
                lastBanner = lang.text(
                    zh: "已关闭开机自动启动。",
                    en: "Launch at Login disabled."
                )
            }
            lastError = nil
            lastErrorWasTelemetry = false
            lastErrorRequiresSettings = false
        } catch {
            launchAtLoginEnabled = launchAtLoginService.isEnabled()
            lastError = error.localizedDescription
            lastErrorWasTelemetry = false
            lastErrorRequiresSettings = false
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

    public func revealLogFile(_ source: LogSource) {
        permissionsService.revealInFinder(url: logTailer.logURL(for: source))
    }

    public func mcpConfigSnippet() -> String {
        moduleManager.mcpConfigSnippet()
    }

    public func clearBanner() {
        lastBanner = nil
    }

    public func clearError() {
        lastError = nil
        lastErrorWasTelemetry = false
        lastErrorRequiresSettings = false
    }

    public func checkForUpdates(silent: Bool = false) async {
        guard !isCheckingUpdates else { return }
        isCheckingUpdates = true
        defer { isCheckingUpdates = false }
        let status = await updateService.checkForUpdates()
        updateStatus = status
        if !silent {
            let lang = currentLanguage()
            if let err = status.errorMessage {
                lastError = lang.text(zh: "检查更新失败：\(err)", en: "Update check: \(err)")
                lastErrorWasTelemetry = false
                lastErrorRequiresSettings = false
            } else if status.updateAvailable {
                if let tag = status.latestTag, status.canHotUpdateBinary {
                    lastBanner = lang.text(
                        zh: "发现新版本 \(tag)，可一键热更新。",
                        en: "New release \(tag) is ready for one-click hot update."
                    )
                } else {
                    lastBanner = lang.text(
                        zh: "发现新更新：origin/main 领先 \(status.commitsBehind) 个提交。",
                        en: "Update available: \(status.commitsBehind) new commit(s) on origin/main."
                    )
                }
                lastError = nil
                lastErrorRequiresSettings = false
            } else {
                let currentVer = "v\(status.currentVersion)"
                lastBanner = lang.text(
                    zh: "Gemini Web Studio 已是最新 (\(currentVer))。",
                    en: "Gemini Web Studio is up to date (\(currentVer))."
                )
                lastError = nil
                lastErrorRequiresSettings = false
            }
        }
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

    public func installUpdateAndRelaunch(preferReleaseBinary: Bool = true) async -> Bool {
        guard !isUpdatingApp else { return false }
        isUpdatingApp = true
        updateStageText = currentLanguage().text(zh: "正在准备更新…", en: "Preparing update…")
        updateProgress = 0.05
        defer {
            isUpdatingApp = false
            updateStageText = nil
            updateProgress = nil
        }
        let result = await updateService.applyUpdate(
            preferReleaseBinary: preferReleaseBinary,
            cachedStatus: updateStatus,
            onProgress: { [weak self] stage, fraction in
                Task { @MainActor [weak self] in
                    self?.updateStageText = stage
                    self?.updateProgress = fraction
                }
            }
        )
        if result.ok {
            lastBanner = result.message
            lastError = nil
            lastErrorRequiresSettings = false
            if result.shouldRelaunch {
                UpdateService.scheduleRelaunchAndTerminate(appPath: updateService.resolvedInstallDestination())
                return true
            }
        } else {
            lastError = result.message
            lastErrorWasTelemetry = false
            lastErrorRequiresSettings = false
        }
        return false
    }
}
