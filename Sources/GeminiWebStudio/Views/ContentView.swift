import AppKit
import GeminiWebCoreKit
import SwiftUI

enum SidebarDestination: String, CaseIterable, Identifiable {
    case overview, connect, gateway, mcp, approver, settings
    var id: String { rawValue }
    static let topItems: [SidebarDestination] = [.overview, .connect]
    static let serviceItems: [SidebarDestination] = [.gateway, .mcp, .approver]

    func title(in lang: ResolvedStudioLanguage) -> String {
        switch self {
        case .overview: lang.text(zh: "概览", en: "Overview")
        case .connect: lang.text(zh: "接入", en: "Connect")
        case .gateway: lang.text(zh: "API 网关", en: "API Gateway")
        case .mcp: "MCP"
        case .approver: lang.text(zh: "自动批准", en: "Auto-Approver")
        case .settings: lang.text(zh: "设置", en: "Settings")
        }
    }

    var symbol: String {
        switch self {
        case .overview: "sparkles.rectangle.stack"
        case .connect: "cable.connector"
        case .gateway: "waveform.path.ecg"
        case .mcp: "puzzlepiece.extension"
        case .approver: "checkmark.shield"
        case .settings: "gearshape"
        }
    }

    var shortcutKey: KeyEquivalent? {
        switch self {
        case .overview: "1"
        case .connect: "2"
        case .gateway: "3"
        case .mcp: "4"
        case .approver: "5"
        case .settings: ","
        }
    }
}

enum GatewayTab: String, CaseIterable, Identifiable {
    case queue, requests, logs, service
    var id: String { rawValue }
    func title(in lang: ResolvedStudioLanguage) -> String {
        switch self {
        case .requests: lang.text(zh: "请求记录", en: "Requests")
        case .queue: lang.text(zh: "实时队列", en: "Queue")
        case .logs: lang.text(zh: "运行日志", en: "Logs")
        case .service: lang.text(zh: "服务管理", en: "Service")
        }
    }
}

enum MCPTab: String, CaseIterable, Identifiable {
    case monitor, clients
    var id: String { rawValue }
    func title(in lang: ResolvedStudioLanguage) -> String {
        self == .monitor ? lang.text(zh: "运行监控", en: "Monitor") : lang.text(zh: "客户端注册", en: "Clients")
    }
}

enum SettingsTab: String, CaseIterable, Identifiable {
    case general, access, updates, advanced
    var id: String { rawValue }
    func title(in lang: ResolvedStudioLanguage) -> String {
        switch self {
        case .general: lang.text(zh: "通用", en: "General")
        case .access: lang.text(zh: "授权与凭据", en: "Auth & Access")
        case .updates: lang.text(zh: "更新与签名", en: "Updates")
        case .advanced: lang.text(zh: "高级", en: "Advanced")
        }
    }
}

struct ContentView: View {
    @Bindable var store: AppStore
    @State var selection: SidebarDestination = .overview
    @State var gatewayTab: GatewayTab = .queue
    @State var mcpTab: MCPTab = .monitor
    @State var settingsTab: SettingsTab = .general
    @State var sidebarVisible = true
    @State var hoveredNav: SidebarDestination?
    @State var showStatusPopover = false
    @AppStorage("geminiStudioAppearance") private var appearanceRaw: String = GeminiAppearanceMode.system.rawValue
    @AppStorage("geminiStudioLanguage") private var languageRaw: String = AppLanguageMode.system.rawValue
    @AppStorage(AppStore.firstRunNoticeDismissedKey) var firstRunNoticeDismissed = false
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

    private var appearanceMode: GeminiAppearanceMode { forcedAppearance ?? GeminiAppearanceMode(rawValue: appearanceRaw) ?? .system }
    private var resolvedLang: ResolvedStudioLanguage { (AppLanguageMode(rawValue: languageRaw) ?? .system).resolved() }
    private var effectiveScheme: ColorScheme { appearanceMode.preferredColorScheme ?? systemColorScheme }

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
                    .overlay(alignment: .trailing) { Rectangle().fill(palette.dividerSubtle).frame(width: 0.5) }
                    .transition(.move(edge: .leading).combined(with: .opacity))
            }

            ZStack(alignment: .top) {
                palette.canvas.ignoresSafeArea()
                if effectiveScheme == .dark {
                    RadialGradient(colors: [palette.blue.opacity(0.06), .clear], center: .top, startRadius: 0, endRadius: 420)
                        .frame(height: 260)
                        .allowsHitTesting(false)
                        .ignoresSafeArea()
                }
                VStack(spacing: 0) {
                    topBar(palette: palette, lang: lang)
                    if !firstRunNoticeDismissed { firstRunNoticeCard(palette: palette, lang: lang) }
                    detailView.frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .overlay(alignment: .topTrailing) { floatingToastOverlay(palette: palette, lang: lang) }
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
            if !Task.isCancelled, store.lastBanner != nil { store.clearBanner() }
        }
        .onChange(of: selection) { _, newSel in
            store.setViewingLogs(newSel == .gateway && gatewayTab == .logs)
            Task {
                if newSel == .connect { await store.refreshClientConnections() }
                if newSel == .mcp { await store.refreshMCPMonitor() }
                if newSel != .overview { await store.refreshModulesAndPermissions() }
            }
        }
        .onChange(of: gatewayTab) { _, newTab in
            store.setViewingLogs(selection == .gateway && newTab == .logs)
        }
        .background { keyboardShortcutButtons }
    }

    private func navigate(_ action: @escaping () -> Void) {
        withAnimation(StudioMotion.spring(reduceMotion: reduceMotion), action)
    }

    @ViewBuilder
    private var detailView: some View {
        switch selection {
        case .overview:
            OverviewView(store: store, navigateTo: { dest in navigate { selection = dest } }, openGatewayTab: { tab in
                navigate { gatewayTab = tab; selection = .gateway }
            })
        case .connect:
            ConnectView(store: store, openModules: { navigate { gatewayTab = .service; selection = .gateway } })
        case .gateway:
            Group {
                switch gatewayTab {
                case .requests: RequestsView(store: store, openServiceLogs: { navigate { gatewayTab = .logs } })
                case .queue: QueueSchedulerView(store: store)
                case .logs: ServiceLogsView(store: store)
                case .service:
                    ModulesView(
                        store: store, scope: .api,
                        openScheduler: { navigate { gatewayTab = .queue } },
                        openRequests: { navigate { gatewayTab = .requests } }
                    )
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .mcp:
            Group {
                switch mcpTab {
                case .monitor: MCPMonitorView(store: store)
                case .clients:
                    ModulesView(store: store, scope: .mcp, openScheduler: {
                        navigate { gatewayTab = .queue; selection = .gateway }
                    })
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .approver:
            ApproverWorkspaceView(store: store).frame(maxWidth: .infinity, maxHeight: .infinity)
        case .settings:
            SettingsView(store: store, selectedTab: $settingsTab)
        }
    }
}
