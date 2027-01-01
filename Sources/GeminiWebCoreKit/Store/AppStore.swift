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
            guard Self.isValidGatewayURL(trimmed) else { return }
            userDefaults.set(trimmed, forKey: Self.baseURLDefaultsKey)
            if trimmed != oldValue.trimmingCharacters(in: .whitespacesAndNewlines) {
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
    public internal(set) var mcpMonitor: MCPMonitorSnapshot?
    public var modules: [ModuleStatus] = []
    public var mcpClients: [MCPClientRegistration] = []
    public var clientConnections: [ConnectClientStatus] = []
    public var mutatingConnectClients: Set<ConnectClientID> = []
    public var selectedConnectModel: String = "gemini-4-neon"
    public var lanSharingEnabled: Bool = false
    public var lanSharingURL: String? = nil
    public var lanSharingBusy: Bool = false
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
    public internal(set) var lastErrorRequiresSettings: Bool = false
    public var lastBanner: String?
    public var requestsError: String?
    public var lastUpdatedAt: Date?

    public var studioAppVersion: String {
        (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String)
            .flatMap { $0.isEmpty ? nil : $0 } ?? "0.5.4"
    }

    public var gatewayVersion: String? {
        health?.version
    }

    let moduleManager: ModuleManager
    let clientConnectService: ClientConnectService
    let approverStore: ApproverConfigStore
    let cookieService: CookieRefreshService
    let permissionsService: PermissionsService
    let launchAtLoginService: any LaunchAtLoginControlling
    let logTailer: LogTailer
    let updateService: UpdateService
    let urlSession: URLSession
    let userDefaults: UserDefaults

    var fastPollTask: Task<Void, Never>?
    var slowPollTask: Task<Void, Never>?
    var foregroundRefreshTask: Task<Void, Never>?
    var logsRefreshTask: Task<Void, Never>?
    var isPollingFast: Bool = false
    var pendingFastRefresh: Bool = false
    var fastRefreshWaiters: [CheckedContinuation<Bool, Never>] = []
    var isRefreshingModules: Bool = false
    var pendingModulesRefresh: Bool = false
    var modulesRefreshWaiters: [CheckedContinuation<Bool, Never>] = []
    var isRefreshingLogs: Bool = false
    var pendingLogsRefresh: Bool = false
    var logsRefreshWaiters: [CheckedContinuation<Bool, Never>] = []
    var isRefreshingMCPMonitor: Bool = false
    var connectionGeneration: UInt64 = 0
    var connectRefreshGeneration: UInt64 = 0
    var approverConfigVersion: UInt64 = 0
    var lastErrorWasTelemetry: Bool = false
    var didEnsureCookieRefreshForFDA: Bool = false
    var bannerDismissTask: Task<Void, Never>?

    func currentLanguage() -> ResolvedStudioLanguage {
        let raw = userDefaults.string(forKey: "geminiStudioLanguage") ?? ""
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
        clientConnectService: ClientConnectService = ClientConnectService(),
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
        self.clientConnectService = clientConnectService
        self.approverStore = approverStore
        self.cookieService = cookieService
        self.permissionsService = permissionsService
        self.launchAtLoginService = launchAtLoginService
        self.logTailer = logTailer
        self.updateService = updateService
        self.urlSession = urlSession
        self.approverConfig = approverStore.load()
        self.launchAtLoginEnabled = launchAtLoginService.isEnabled()
        if let gwPlist = moduleManager.plistURL(for: .api) {
            let lanKey = LANSharingService(homeDirectory: moduleManager.homeDirectory, plistURL: gwPlist).status().apiKey
            if !lanKey.isEmpty {
                self.apiKey = lanKey
            }
        }
    }

    func makeClient() -> GatewayClient? {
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
                    await self.refreshMCPMonitor()
                    if self.isViewingLogs {
                        await self.refreshLogs()
                    }
                    if slowTick % 2 == 0 {
                        await self.refreshModulesAndPermissions()
                    }
                } else {
                    await self.refreshQuota()
                    await self.refreshMCPMonitor()
                }
            }
        }
    }

    public func stopPolling() {
        fastPollTask?.cancel()
        fastPollTask = nil
        slowPollTask?.cancel()
        slowPollTask = nil
        foregroundRefreshTask?.cancel()
        foregroundRefreshTask = nil
        logsRefreshTask?.cancel()
        logsRefreshTask = nil
    }

    public func setForegroundActive(_ active: Bool) {
        let wasInactive = !isForegroundActive
        isForegroundActive = active
        if active && wasInactive {
            foregroundRefreshTask?.cancel()
            foregroundRefreshTask = Task { [weak self] in
                guard let self else { return }
                await self.refreshAll()
            }
        }
    }

    public func setViewingLogs(_ viewing: Bool) {
        let wasNotViewing = !isViewingLogs
        isViewingLogs = viewing
        if viewing && wasNotViewing {
            logsRefreshTask?.cancel()
            logsRefreshTask = Task { [weak self] in
                guard let self else { return }
                await self.refreshLogs()
            }
        }
    }

    public func dismissFirstRunNotice() {
        firstRunNoticeDismissed = true
    }

    public func revealLogFile(_ source: LogSource) {
        permissionsService.revealInFinder(url: logTailer.logURL(for: source))
    }

    public func showBanner(_ message: String, autoDismissAfter: Duration = .seconds(3.5)) {
        bannerDismissTask?.cancel()
        lastBanner = message
        bannerDismissTask = Task { [weak self] in
            try? await Task.sleep(for: autoDismissAfter)
            guard !Task.isCancelled, let self else { return }
            if self.lastBanner == message {
                self.lastBanner = nil
            }
        }
    }

    public func clearBanner() {
        bannerDismissTask?.cancel()
        bannerDismissTask = nil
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

    public func refreshMCPMonitor() async {
        guard !isRefreshingMCPMonitor else { return }
        isRefreshingMCPMonitor = true
        defer { isRefreshingMCPMonitor = false }

        let gen = connectionGeneration
        let homeDir = moduleManager.homeDirectory
        let client = makeClient()
        let isRemoteGateway = client.map { !Self.isLoopbackHost($0.baseURL) } ?? false

        if isRemoteGateway, let client {
            if let remote = try? await client.fetchMCPStatus() {
                guard gen == connectionGeneration else { return }
                mcpMonitor = remote
                return
            }
        }

        let localSnapshot = await Task.detached(priority: .utility) {
            MCPMonitorService(homeDirectory: homeDir).snapshot()
        }.value
        guard gen == connectionGeneration else { return }

        if localSnapshot.available {
            mcpMonitor = localSnapshot
            return
        }

        if !isRemoteGateway, let client {
            if let remote = try? await client.fetchMCPStatus() {
                guard gen == connectionGeneration else { return }
                mcpMonitor = remote
                return
            }
        }

        guard gen == connectionGeneration else { return }
        mcpMonitor = localSnapshot
    }

    private nonisolated static func isLoopbackHost(_ url: URL) -> Bool {
        guard let host = url.host?.lowercased() else { return true }
        return host == "127.0.0.1" || host == "localhost" || host == "::1" || host == "[::1]"
    }
}
