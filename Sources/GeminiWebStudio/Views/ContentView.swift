import AppKit
import GeminiWebCoreKit
import SwiftUI

enum SidebarDestination: String, CaseIterable, Identifiable {
    case overview
    case connect
    case gateway
    case mcp
    case approver
    case settings

    var id: String { rawValue }

    static let topItems: [SidebarDestination] = [.overview, .connect]
    static let serviceItems: [SidebarDestination] = [.gateway, .mcp, .approver]

    func title(in lang: ResolvedStudioLanguage) -> String {
        switch self {
        case .overview: return lang.text(zh: "概览", en: "Overview")
        case .connect: return lang.text(zh: "接入", en: "Connect")
        case .gateway: return lang.text(zh: "API 网关", en: "API Gateway")
        case .mcp: return "MCP"
        case .approver: return lang.text(zh: "自动批准", en: "Auto-Approver")
        case .settings: return lang.text(zh: "设置", en: "Settings")
        }
    }

    var symbol: String {
        switch self {
        case .overview: return "sparkles.rectangle.stack"
        case .connect: return "cable.connector"
        case .gateway: return "waveform.path.ecg"
        case .mcp: return "puzzlepiece.extension"
        case .approver: return "checkmark.shield"
        case .settings: return "gearshape"
        }
    }

    var shortcutKey: KeyEquivalent? {
        switch self {
        case .overview: return "1"
        case .connect: return "2"
        case .gateway: return "3"
        case .mcp: return "4"
        case .approver: return "5"
        case .settings: return ","
        }
    }
}

enum GatewayTab: String, CaseIterable, Identifiable {
    case queue
    case requests
    case logs
    case service

    var id: String { rawValue }

    func title(in lang: ResolvedStudioLanguage) -> String {
        switch self {
        case .requests: return lang.text(zh: "请求记录", en: "Requests")
        case .queue: return lang.text(zh: "实时队列", en: "Queue")
        case .logs: return lang.text(zh: "运行日志", en: "Logs")
        case .service: return lang.text(zh: "服务管理", en: "Service")
        }
    }
}

enum MCPTab: String, CaseIterable, Identifiable {
    case monitor
    case clients

    var id: String { rawValue }

    func title(in lang: ResolvedStudioLanguage) -> String {
        switch self {
        case .monitor: return lang.text(zh: "运行监控", en: "Monitor")
        case .clients: return lang.text(zh: "客户端注册", en: "Clients")
        }
    }
}

enum SettingsTab: String, CaseIterable, Identifiable {
    case general
    case access
    case updates
    case advanced

    var id: String { rawValue }

    func title(in lang: ResolvedStudioLanguage) -> String {
        switch self {
        case .general: return lang.text(zh: "通用", en: "General")
        case .access: return lang.text(zh: "授权与凭据", en: "Auth & Access")
        case .updates: return lang.text(zh: "更新与签名", en: "Updates")
        case .advanced: return lang.text(zh: "高级", en: "Advanced")
        }
    }
}

struct ContentView: View {
    @Bindable var store: AppStore
    @State var selection: SidebarDestination = .overview
    @State var gatewayTab: GatewayTab = .queue
    @State var mcpTab: MCPTab = .monitor
    @State var settingsTab: SettingsTab = .general
    @State var sidebarVisible: Bool = true
    @State var hoveredNav: SidebarDestination?
    @State var showStatusPopover: Bool = false
    @AppStorage("geminiStudioAppearance") private var appearanceRaw: String = GeminiAppearanceMode.system.rawValue
    @AppStorage("geminiStudioLanguage") private var languageRaw: String = AppLanguageMode.system.rawValue
    @AppStorage(AppStore.firstRunNoticeDismissedKey) var firstRunNoticeDismissed: Bool = false
    @Environment(\.colorScheme) private var systemColorScheme
    @Environment(\.accessibilityReduceMotion) var reduceMotion
    let forcedAppearance: GeminiAppearanceMode?

    init(
        store: AppStore,
        initialSelection: SidebarDestination = .overview,
        initialGatewayTab: GatewayTab = .queue,
        initialMCPTab: MCPTab = .monitor,
        initialSettingsTab: SettingsTab = .general,
        forcedAppearance: GeminiAppearanceMode? = nil
    ) {
        self.store = store
        self._selection = State(initialValue: initialSelection)
        self._gatewayTab = State(initialValue: initialGatewayTab)
        self._mcpTab = State(initialValue: initialMCPTab)
        self._settingsTab = State(initialValue: initialSettingsTab)
        self.forcedAppearance = forcedAppearance
    }

    private var appearanceMode: GeminiAppearanceMode {
        forcedAppearance ?? GeminiAppearanceMode(rawValue: appearanceRaw) ?? .system
    }

    private var languageMode: AppLanguageMode {
        AppLanguageMode(rawValue: languageRaw) ?? .system
    }

    private var resolvedLang: ResolvedStudioLanguage {
        languageMode.resolved()
    }

    private var effectiveScheme: ColorScheme {
        appearanceMode.preferredColorScheme ?? systemColorScheme
    }

    var body: some View {
        let palette = GeminiPalette(scheme: effectiveScheme)
        let lang = resolvedLang
        HStack(spacing: 0) {
            if sidebarVisible {
                sidebarView(palette: palette, lang: lang)
                    .frame(width: 210)
                    .background {
                        VisualEffectBackground(material: .sidebar, blendingMode: .behindWindow)
                        palette.sidebar.opacity(effectiveScheme == .dark ? 0.72 : 0.65)
                    }
                    .overlay(alignment: .trailing) {
                        Rectangle()
                            .fill(palette.dividerSubtle)
                            .frame(width: 0.5)
                    }
                    .transition(.move(edge: .leading).combined(with: .opacity))
            }

            ZStack(alignment: .top) {
                palette.canvas.ignoresSafeArea()

                if effectiveScheme == .dark {
                    RadialGradient(
                        colors: [palette.blue.opacity(0.06), Color.clear],
                        center: .top,
                        startRadius: 0,
                        endRadius: 420
                    )
                    .frame(height: 260)
                    .allowsHitTesting(false)
                    .ignoresSafeArea()
                }

                VStack(spacing: 0) {
                    topBar(palette: palette, lang: lang)

                    if !firstRunNoticeDismissed {
                        firstRunNoticeCard(palette: palette, lang: lang)
                    }

                    detailView
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .overlay(alignment: .topTrailing) {
                    floatingToastOverlay(palette: palette, lang: lang)
                }
            }
        }
        .ignoresSafeArea(.container, edges: .top)
        .environment(\.colorScheme, effectiveScheme)
        .preferredColorScheme(appearanceMode.preferredColorScheme)
        .environment(\.studioLang, lang)
        .onAppear {
            store.setViewingLogs(selection == .gateway && gatewayTab == .logs)
            Task { await store.refreshMCPMonitor() }
        }
        .task(id: store.lastBanner) {
            guard store.lastBanner != nil else { return }
            try? await Task.sleep(for: .seconds(3.5))
            guard !Task.isCancelled, store.lastBanner != nil else { return }
            store.clearBanner()
        }
        .onChange(of: selection) { _, newSelection in
            store.setViewingLogs(newSelection == .gateway && gatewayTab == .logs)
            if newSelection == .connect {
                Task {
                    await store.refreshClientConnections()
                    await store.refreshModulesAndPermissions()
                }
            } else if newSelection == .mcp {
                Task {
                    await store.refreshMCPMonitor()
                    await store.refreshModulesAndPermissions()
                }
            } else if newSelection == .gateway || newSelection == .approver || newSelection == .settings {
                Task { await store.refreshModulesAndPermissions() }
            }
        }
        .onChange(of: gatewayTab) { _, newTab in
            store.setViewingLogs(selection == .gateway && newTab == .logs)
        }
        .background {
            keyboardShortcutButtons
        }
    }

    @ViewBuilder
    private var detailView: some View {
        switch selection {
        case .overview:
            OverviewView(store: store, navigateTo: { dest in
                withAnimation(StudioMotion.spring(reduceMotion: reduceMotion)) {
                    selection = dest
                }
            }, openGatewayTab: { tab in
                withAnimation(StudioMotion.spring(reduceMotion: reduceMotion)) {
                    gatewayTab = tab
                    selection = .gateway
                }
            })
        case .connect:
            ConnectView(store: store, openModules: {
                withAnimation(StudioMotion.spring(reduceMotion: reduceMotion)) {
                    gatewayTab = .service
                    selection = .gateway
                }
            }, embeddedInShell: true)
        case .gateway:
            gatewayView(lang: resolvedLang)
        case .mcp:
            mcpView(lang: resolvedLang)
        case .approver:
            approverView(lang: resolvedLang)
        case .settings:
            SettingsView(store: store, selectedTab: $settingsTab, embeddedInShell: true)
        }
    }

    private func gatewayView(lang: ResolvedStudioLanguage) -> some View {
        Group {
            switch gatewayTab {
            case .requests:
                RequestsView(store: store, embedded: true, openServiceLogs: {
                    withAnimation(StudioMotion.spring(reduceMotion: reduceMotion)) {
                        gatewayTab = .logs
                    }
                })
            case .queue:
                QueueSchedulerView(store: store, embedded: true)
            case .logs:
                ServiceLogsView(store: store, embedded: true)
            case .service:
                ModulesView(
                    store: store,
                    scope: .api,
                    embeddedInWorkspace: true,
                    openScheduler: {
                        withAnimation(StudioMotion.spring(reduceMotion: reduceMotion)) {
                            gatewayTab = .queue
                        }
                    },
                    openRequests: {
                        withAnimation(StudioMotion.spring(reduceMotion: reduceMotion)) {
                            gatewayTab = .requests
                        }
                    }
                )
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func mcpView(lang: ResolvedStudioLanguage) -> some View {
        Group {
            switch mcpTab {
            case .monitor:
                MCPMonitorView(store: store, embeddedInWorkspace: true)
            case .clients:
                ModulesView(
                    store: store,
                    scope: .mcp,
                    embeddedInWorkspace: true,
                    openScheduler: {
                        withAnimation(StudioMotion.spring(reduceMotion: reduceMotion)) {
                            gatewayTab = .queue
                            selection = .gateway
                        }
                    }
                )
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func approverView(lang: ResolvedStudioLanguage) -> some View {
        ApproverWorkspaceView(store: store)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
