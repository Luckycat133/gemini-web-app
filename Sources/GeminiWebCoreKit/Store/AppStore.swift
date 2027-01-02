import Foundation
import Observation

@MainActor
@Observable
public final class AppStore {
    private static let baseURLDefaultsKey = "gemini_web_studio.gateway_base_url"
    public static let firstRunNoticeDismissedKey = "geminiStudioFirstRunNoticeDismissedV1"

    public var firstRunNoticeDismissed: Bool {
        didSet { userDefaults.set(firstRunNoticeDismissed, forKey: Self.firstRunNoticeDismissedKey) }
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
    public var apiKey = "" { didSet { connectionGeneration &+= 1 } }
    public var isGatewayOnline = false
    public private(set) var isForegroundActive = true
    public private(set) var isViewingLogs = false
    public private(set) var activeLogSource: LogSource = .gateway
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
    public var selectedConnectModel = "gemini-4-neon"
    public var lanSharingEnabled = false
    public var lanSharingURL: String? = nil
    public var lanSharingBusy = false
    public var approverConfig = ApproverConfig()
    public var isApproverUsingStudioHost = false
    public var permissions: PermissionsSnapshot?
    public var gatewayLogs: [ParsedLogEntry] = []
    public var approverLogs: [ParsedLogEntry] = []
    public var isRefreshingCookies = false
    public var isTestingGateway = false
    public var endpointPreflight: EndpointPreflightReport?
    public var isRunningPreflight = false
    public var launchAtLoginEnabled = false
    public var mutatingModules: Set<ModuleKind> = []
    public var isSavingConfig = false
    public var updateStatus: AppUpdateStatus?
    public var isCheckingUpdates = false
    public var isUpdatingApp = false
    public var updateStageText: String?
    public var updateProgress: Double?
    public var lastError: String?
    public internal(set) var lastErrorRequiresSettings = false
    public var lastBanner: String?
    public var requestsError: String?
    public var lastUpdatedAt: Date?

    public var studioAppVersion: String {
        (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String).flatMap { $0.isEmpty ? nil : $0 } ?? "0.5.5"
    }
    public var gatewayVersion: String? { health?.version }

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

    @ObservationIgnored var fastPollTask: Task<Void, Never>?
    @ObservationIgnored var slowPollTask: Task<Void, Never>?
    @ObservationIgnored var foregroundRefreshTask: Task<Void, Never>?
    @ObservationIgnored var logsRefreshTask: Task<Void, Never>?
    @ObservationIgnored var bannerDismissTask: Task<Void, Never>?
    @ObservationIgnored var isPollingFast = false
    @ObservationIgnored var pendingFastRefresh = false
    @ObservationIgnored var fastRefreshWaiters: [CheckedContinuation<Bool, Never>] = []
    @ObservationIgnored var isRefreshingModules = false
    @ObservationIgnored var pendingModulesRefresh = false
    @ObservationIgnored var modulesRefreshWaiters: [CheckedContinuation<Bool, Never>] = []
    @ObservationIgnored var isRefreshingLogs = false
    @ObservationIgnored var pendingLogsRefresh = false
    @ObservationIgnored var logsRefreshWaiters: [CheckedContinuation<Bool, Never>] = []
    @ObservationIgnored var isRefreshingMCPMonitor = false
    @ObservationIgnored var connectionGeneration: UInt64 = 0
    @ObservationIgnored var connectRefreshGeneration: UInt64 = 0
    @ObservationIgnored var approverConfigVersion: UInt64 = 0
    @ObservationIgnored var lastErrorWasTelemetry = false
    @ObservationIgnored var didEnsureCookieRefreshForFDA = false

    func currentLanguage() -> ResolvedStudioLanguage {
        (AppLanguageMode(rawValue: userDefaults.string(forKey: "geminiStudioLanguage") ?? "") ?? .system).resolved()
    }

    public nonisolated static func validatedGatewayURL(_ raw: String) -> URL? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let c = URLComponents(string: trimmed),
              let scheme = c.scheme?.lowercased(), scheme == "http" || scheme == "https",
              let host = c.host, !host.isEmpty else { return nil }
        return c.url
    }

    public nonisolated static func isValidGatewayURL(_ raw: String) -> Bool { validatedGatewayURL(raw) != nil }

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
        let saved = userDefaults.string(forKey: Self.baseURLDefaultsKey)?.trimmingCharacters(in: .whitespacesAndNewlines)
        self.gatewayBaseURL = saved.flatMap { Self.isValidGatewayURL($0) ? $0 : nil } ?? "http://127.0.0.1:18090"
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
            if !lanKey.isEmpty { self.apiKey = lanKey }
        }
    }

    func makeClient() -> GatewayClient? {
        Self.validatedGatewayURL(gatewayBaseURL).map { GatewayClient(baseURL: $0, apiKey: apiKey.isEmpty ? nil : apiKey, session: urlSession) }
    }

    public func startPolling() {
        guard fastPollTask == nil else { return }
        fastPollTask = Task { [weak self] in
            guard let self else { return }
            await self.refreshAll()
            while !Task.isCancelled {
                try? await Task.sleep(for: self.isForegroundActive ? .milliseconds(2500) : .seconds(12))
                guard !Task.isCancelled else { break }
                if self.isForegroundActive { await self.refreshFastTelemetry() } else { await self.refreshHealthOnly() }
            }
        }
        slowPollTask = Task { [weak self] in
            guard let self else { return }
            await self.checkForUpdates(silent: true)
            var tick: UInt64 = 0
            while !Task.isCancelled {
                try? await Task.sleep(for: self.isForegroundActive ? .seconds(15) : .seconds(60))
                guard !Task.isCancelled else { break }
                tick &+= 1
                if self.isForegroundActive {
                    await self.refreshQuota()
                    await self.refreshMCPMonitor()
                    if self.isViewingLogs { await self.refreshLogs(source: self.activeLogSource) }
                    if tick % 2 == 0 {
                        await self.refreshRuntimeConfig()
                        await self.refreshModulesAndPermissions()
                    }
                } else if self.isGatewayOnline && tick % 2 == 0 {
                    await self.refreshQuota()
                }
            }
        }
    }

    public func stopPolling() {
        [fastPollTask, slowPollTask, foregroundRefreshTask, logsRefreshTask].forEach { $0?.cancel() }
        fastPollTask = nil
        slowPollTask = nil
        foregroundRefreshTask = nil
        logsRefreshTask = nil
    }

    public func setForegroundActive(_ active: Bool) {
        let wasInactive = !isForegroundActive
        isForegroundActive = active
        guard active && wasInactive else { return }
        foregroundRefreshTask?.cancel()
        foregroundRefreshTask = Task { [weak self] in await self?.refreshAll() }
    }

    public func setViewingLogs(_ viewing: Bool) {
        let wasNotViewing = !isViewingLogs
        isViewingLogs = viewing
        guard viewing && wasNotViewing else { return }
        logsRefreshTask?.cancel()
        logsRefreshTask = Task { [weak self] in if let self { await self.refreshLogs(source: self.activeLogSource) } }
    }

    public func setActiveLogSource(_ source: LogSource) {
        let changed = activeLogSource != source
        activeLogSource = source
        guard isViewingLogs && changed else { return }
        logsRefreshTask?.cancel()
        logsRefreshTask = Task { [weak self] in await self?.refreshLogs(source: source) }
    }

    public func dismissFirstRunNotice() { firstRunNoticeDismissed = true }
    public func revealLogFile(_ source: LogSource) { permissionsService.revealInFinder(url: logTailer.logURL(for: source)) }

    public func showBanner(_ message: String, autoDismissAfter: Duration = .seconds(3.5)) {
        bannerDismissTask?.cancel()
        lastBanner = message
        bannerDismissTask = Task { [weak self] in
            try? await Task.sleep(for: autoDismissAfter)
            guard !Task.isCancelled, let self, self.lastBanner == message else { return }
            self.lastBanner = nil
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

    func setActionError(_ message: String, requiresSettings: Bool = false) {
        lastError = message
        lastErrorWasTelemetry = false
        lastErrorRequiresSettings = requiresSettings
    }

    func setActionSuccess(_ message: String, autoDismiss: Bool = false) {
        if autoDismiss { showBanner(message) } else { lastBanner = message }
        clearError()
    }
}
