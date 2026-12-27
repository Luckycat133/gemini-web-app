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
    static let productItems: [SidebarDestination] = [.gateway, .mcp, .approver]

    func title(in lang: ResolvedStudioLanguage) -> String {
        switch self {
        case .overview: return lang.text(zh: "概览", en: "Overview")
        case .connect: return lang.text(zh: "接入", en: "Connect")
        case .gateway: return lang.text(zh: "API 网关", en: "API Gateway")
        case .mcp: return lang.text(zh: "MCP 服务", en: "MCP Server")
        case .approver: return lang.text(zh: "自动批准", en: "Auto-Approver")
        case .settings: return lang.text(zh: "设置与授权", en: "Settings & Access")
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
    case requests
    case queue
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

struct ContentView: View {
    @Bindable var store: AppStore
    @State private var selection: SidebarDestination = .overview
    @State private var gatewayTab: GatewayTab = .requests
    @State private var mcpTab: MCPTab = .monitor
    @State private var sidebarVisible: Bool = true
    @State private var hoveredNav: SidebarDestination?
    @State private var showStatusPopover: Bool = false
    @AppStorage("geminiStudioAppearance") private var appearanceRaw: String = GeminiAppearanceMode.system.rawValue
    @AppStorage("geminiStudioLanguage") private var languageRaw: String = AppLanguageMode.system.rawValue
    @AppStorage(AppStore.firstRunNoticeDismissedKey) private var firstRunNoticeDismissed: Bool = false
    @Environment(\.colorScheme) private var systemColorScheme

    private var appearanceMode: GeminiAppearanceMode {
        GeminiAppearanceMode(rawValue: appearanceRaw) ?? .system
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
                    .frame(width: 224)
                    .background(palette.sidebar)
                    .overlay(alignment: .trailing) {
                        Rectangle()
                            .fill(palette.dividerSubtle)
                            .frame(width: 0.5)
                    }
                    .transition(.move(edge: .leading).combined(with: .opacity))
            }

            ZStack(alignment: .top) {
                palette.canvas.ignoresSafeArea()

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

    private func sidebarView(palette: GeminiPalette, lang: ResolvedStudioLanguage) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            // Top bar inset aligned with macOS traffic lights (mirrors Gemini.app)
            HStack {
                Spacer()
                Button {
                    withAnimation(.spring(response: 0.32, dampingFraction: 0.84)) {
                        sidebarVisible.toggle()
                    }
                } label: {
                    Image(systemName: "sidebar.leading")
                        .font(.system(size: 14, weight: .regular))
                        .foregroundStyle(palette.textTertiary)
                        .frame(width: 30, height: 30)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .help(lang.text(zh: "收起侧边栏", en: "Hide Sidebar"))
                .accessibilityLabel(lang.text(zh: "收起侧边栏", en: "Hide Sidebar"))
            }
            .padding(.top, 10)
            .padding(.trailing, 12)
            .padding(.bottom, 10)

            // Native Gemini.app wordmark lockup
            HStack(spacing: 10) {
                GeminiSparkleView(size: 20)
                Text("Gemini Studio")
                    .font(.system(size: 17.5, weight: .regular))
                    .foregroundStyle(palette.textPrimary)
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 16)

            // Primary navigation group (top, no section header — matching Gemini.app)
            VStack(spacing: 3) {
                ForEach(SidebarDestination.topItems) { item in
                    sidebarRow(item: item, palette: palette, lang: lang)
                }
            }
            .padding(.horizontal, 10)

            Text(lang.text(zh: "产品线", en: "Products"))
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(palette.textTertiary)
                .padding(.top, 14)
                .padding(.horizontal, 14)
                .padding(.bottom, 4)

            VStack(spacing: 3) {
                ForEach(SidebarDestination.productItems) { item in
                    sidebarRow(item: item, palette: palette, lang: lang)
                }
            }
            .padding(.horizontal, 10)

            Spacer()

            // Hot-Update Available Callout Pill
            if let upd = store.updateStatus, upd.hasEffectiveUpdate {
                Button {
                    withAnimation(.spring(response: 0.28, dampingFraction: 0.86)) {
                        selection = .settings
                    }
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "arrow.down.circle.fill")
                            .font(.system(size: 13.5))
                        Text(
                            upd.latestTag.map { lang.text(zh: "更新至 \($0)", en: "Update \($0)") }
                                ?? lang.text(zh: "有新版本可用", en: "Update Available")
                        )
                        .font(.system(size: 12.5, weight: .medium))
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.system(size: 10.5, weight: .medium))
                    }
                    .foregroundStyle(palette.onPrimary)
                    .padding(.horizontal, 13)
                    .frame(height: 34)
                    .background(palette.primaryFill, in: Capsule())
                }
                .buttonStyle(.plain)
                .padding(.horizontal, 12)
                .padding(.bottom, 10)
            }

            // Pinned bottom Settings & Account button (mirrors Gemini.app's bottom-left account/settings row)
            pinnedSettingsFooter(palette: palette, lang: lang)
                .padding(.horizontal, 10)
                .padding(.bottom, 12)
        }
    }

    private func sidebarRow(
        item: SidebarDestination,
        palette: GeminiPalette,
        lang: ResolvedStudioLanguage
    ) -> some View {
        let isSelected = selection == item
        let isHovered = hoveredNav == item
        let axOK = store.permissions?.accessibilityTrusted ?? true
        let fdaOK = store.permissions?.chromeCookiesReadable ?? true
        let needsAccessAttention = item == .settings && store.permissions != nil && (!axOK || !fdaOK)

        return Button {
            withAnimation(.spring(response: 0.28, dampingFraction: 0.86)) {
                selection = item
            }
        } label: {
            HStack(spacing: 11) {
                Image(systemName: item.symbol)
                    .font(.system(size: 13.5, weight: isSelected ? .medium : .regular))
                    .foregroundStyle(isSelected ? palette.pillActiveText : palette.textSecondary)
                    .frame(width: 20)
                Text(item.title(in: lang))
                    .font(.system(size: 13.5, weight: isSelected ? .medium : .regular))
                    .foregroundStyle(isSelected ? palette.pillActiveText : palette.textPrimary)
                    .lineLimit(1)
                Spacer()
                if item == .gateway {
                    let pending = (store.queue?.concurrency.active ?? 0) + (store.queue?.concurrency.queued ?? 0)
                    if pending > 0 {
                        Text("\(pending)")
                            .font(.system(size: 11, weight: .medium))
                            .monospacedDigit()
                            .padding(.horizontal, 7.5)
                            .padding(.vertical, 2)
                            .background(palette.primaryFill, in: Capsule())
                            .foregroundStyle(palette.onPrimary)
                    }
                } else if item == .mcp {
                    let summary = store.mcpMonitor?.operationsSummary
                    let issuesOrRunning = (summary?.failed ?? 0) + (summary?.running ?? 0)
                    if issuesOrRunning > 0 {
                        Text("\(issuesOrRunning)")
                            .font(.system(size: 11, weight: .medium))
                            .monospacedDigit()
                            .padding(.horizontal, 7.5)
                            .padding(.vertical, 2)
                            .background(
                                (summary?.failed ?? 0) > 0 ? palette.warning : palette.primaryFill,
                                in: Capsule()
                            )
                            .foregroundStyle((summary?.failed ?? 0) > 0 ? Color.black : palette.onPrimary)
                    }
                } else if item == .approver {
                    let approverEnabled = store.runtimeConfig?.webTaskApprovalsEnabled
                        ?? store.health?.webTaskApprovalsEnabled
                        ?? false
                    if approverEnabled {
                        Circle()
                            .fill(palette.positive)
                            .frame(width: 6.5, height: 6.5)
                    }
                } else if needsAccessAttention {
                    Circle()
                        .fill(palette.warning)
                        .frame(width: 6.5, height: 6.5)
                }
            }
            .padding(.horizontal, 13)
            .frame(height: 36)
            .background(
                (isSelected ? palette.pillActive : (isHovered ? palette.surfaceChip.opacity(0.65) : Color.clear)),
                in: Capsule()
            )
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            hoveredNav = hovering ? item : (hoveredNav == item ? nil : hoveredNav)
        }
    }

    private func pinnedSettingsFooter(palette: GeminiPalette, lang: ResolvedStudioLanguage) -> some View {
        let isSelected = selection == .settings
        let isHovered = hoveredNav == .settings
        let isDegraded = store.isGatewayOnline && (store.health?.isDegraded == true)
        let dotColor: Color = !store.isGatewayOnline ? palette.negative : (isDegraded ? palette.warning : palette.positive)
        let tierText = store.quota?.tier?.uppercased()

        let subtitle: String = {
            let studioLabel = "v\(store.studioAppVersion)"
            if !store.isGatewayOnline {
                return "\(studioLabel) · \(lang.text(zh: "离线", en: "Offline"))"
            }
            var parts: [String] = [studioLabel]
            if let tier = tierText, !tier.isEmpty { parts.append(tier) }
            return parts.joined(separator: " · ")
        }()

        return Button {
            withAnimation(.spring(response: 0.28, dampingFraction: 0.86)) {
                selection = .settings
            }
        } label: {
            HStack(spacing: 10) {
                ZStack {
                    Circle()
                        .fill(palette.surfaceChip)
                        .frame(width: 30, height: 30)
                    GeminiSparkleView(size: 14)
                    Circle()
                        .fill(dotColor)
                        .frame(width: 7.5, height: 7.5)
                        .overlay(Circle().stroke(palette.sidebar, lineWidth: 1.5))
                        .offset(x: 10, y: 10)
                }

                VStack(alignment: .leading, spacing: 1.5) {
                    Text(SidebarDestination.settings.title(in: lang))
                        .font(.system(size: 12.5, weight: isSelected ? .semibold : .medium))
                        .foregroundStyle(isSelected ? palette.pillActiveText : palette.textPrimary)
                        .lineLimit(1)
                        .layoutPriority(1)
                    Text(subtitle)
                        .font(.system(size: 11, weight: .regular))
                        .foregroundStyle(palette.textTertiary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                if store.updateStatus?.hasEffectiveUpdate == true {
                    Circle()
                        .fill(palette.blue)
                        .frame(width: 7, height: 7)
                } else if let perms = store.permissions, (!perms.accessibilityTrusted || !perms.chromeCookiesReadable) {
                    Circle()
                        .fill(palette.warning)
                        .frame(width: 7, height: 7)
                } else {
                    Image(systemName: "gearshape")
                        .font(.system(size: 12.5))
                        .foregroundStyle(isSelected ? palette.pillActiveText : palette.textTertiary)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(
                (isSelected ? palette.pillActive : (isHovered ? palette.surfaceChip.opacity(0.65) : Color.clear)),
                in: RoundedRectangle(cornerRadius: 14, style: .continuous)
            )
            .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            hoveredNav = hovering ? .settings : (hoveredNav == .settings ? nil : hoveredNav)
        }
    }

    private func topBar(palette: GeminiPalette, lang: ResolvedStudioLanguage) -> some View {
        let isDegraded = store.isGatewayOnline && (store.health?.isDegraded == true)
        return HStack(spacing: 10) {
            if !sidebarVisible {
                Button {
                    withAnimation(.spring(response: 0.32, dampingFraction: 0.84)) {
                        sidebarVisible = true
                    }
                } label: {
                    Image(systemName: "sidebar.leading")
                }
                .buttonStyle(GeminiIconCircleButtonStyle())
                .padding(.leading, 56)
                .help(lang.text(zh: "展开侧边栏", en: "Show Sidebar"))
                .accessibilityLabel(lang.text(zh: "展开侧边栏", en: "Show Sidebar"))
            }

            Spacer()

            // Single clean interactive status popover pill (renders native SwiftUI dot + glass capsule)
            let statusText = !store.isGatewayOnline
                ? lang.text(zh: "离线", en: "Offline")
                : (isDegraded ? lang.text(zh: "需关注", en: "Degraded") : lang.text(zh: "已连接", en: "Connected"))
            let dotColor: Color = !store.isGatewayOnline ? palette.negative : (isDegraded ? palette.warning : palette.positive)

            Button {
                showStatusPopover.toggle()
            } label: {
                HStack(spacing: 7) {
                    if store.isRefreshingCookies {
                        ProgressView().controlSize(.mini)
                    } else {
                        Circle().fill(dotColor).frame(width: 7, height: 7)
                    }
                    Text(statusText)
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(palette.textPrimary)
                        .lineLimit(1)
                    Image(systemName: "chevron.down")
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(palette.textTertiary)
                }
                .padding(.horizontal, 12)
                .frame(height: 30)
                .background(palette.surfaceHero, in: Capsule())
                .overlay(Capsule().strokeBorder(palette.glassStroke, lineWidth: 0.6))
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .fixedSize()
            .popover(isPresented: $showStatusPopover, arrowEdge: .bottom) {
                VStack(alignment: .leading, spacing: 4) {
                    popoverMenuRow(
                        title: lang.text(zh: "立即刷新状态", en: "Refresh Now"),
                        symbol: "arrow.clockwise",
                        palette: palette
                    ) {
                        showStatusPopover = false
                        Task { await store.refreshAll() }
                    }
                    popoverMenuRow(
                        title: lang.text(zh: "刷新浏览器 Cookie", en: "Refresh Browser Cookies"),
                        symbol: "key.radiowaves.forward",
                        disabled: store.isRefreshingCookies,
                        palette: palette
                    ) {
                        showStatusPopover = false
                        Task { await store.refreshCookiesNow() }
                    }
                    Divider().overlay(palette.dividerSubtle).padding(.vertical, 4)
                    popoverMenuRow(
                        title: lang.text(zh: "复制脱敏诊断报告", en: "Copy Sanitized Diagnostics"),
                        symbol: "doc.on.doc",
                        palette: palette
                    ) {
                        showStatusPopover = false
                        let report = store.sanitizedDiagnosticsReport()
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(report, forType: .string)
                        store.showBanner(lang.text(zh: "已复制脱敏诊断报告", en: "Copied sanitized diagnostics report"))
                    }
                }
                .padding(8)
                .frame(minWidth: 210)
            }
        }
        .padding(.horizontal, 28)
        .padding(.top, 14)
        .padding(.bottom, 8)
    }

    private func popoverMenuRow(
        title: String,
        symbol: String,
        disabled: Bool = false,
        palette: GeminiPalette,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 9) {
                Image(systemName: symbol)
                    .font(.system(size: 12))
                    .foregroundStyle(palette.textSecondary)
                    .frame(width: 16)
                Text(title)
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(disabled ? palette.textTertiary : palette.textPrimary)
                    .lineLimit(1)
                Spacer()
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(.plain)
        .disabled(disabled)
    }

    @ViewBuilder
    private func floatingToastOverlay(palette: GeminiPalette, lang: ResolvedStudioLanguage) -> some View {
        VStack(alignment: .trailing, spacing: 8) {
            if let banner = store.lastBanner {
                toastStrip(
                    tone: .positive,
                    message: banner,
                    palette: palette,
                    dismiss: { store.clearBanner() }
                )
                .transition(.move(edge: .top).combined(with: .opacity))
            }
            if let err = store.lastError {
                toastStrip(
                    tone: .warning,
                    message: err,
                    palette: palette,
                    actionTitle: (store.lastErrorRequiresSettings && selection != .settings)
                        ? lang.text(zh: "前往设置", en: "Open Settings")
                        : nil,
                    action: {
                        withAnimation(.spring(response: 0.28, dampingFraction: 0.86)) {
                            selection = .settings
                        }
                    },
                    dismiss: { store.clearError() }
                )
                .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .frame(maxWidth: 440, alignment: .trailing)
        .padding(.top, 52)
        .padding(.trailing, 24)
        .animation(.spring(response: 0.28, dampingFraction: 0.86), value: store.lastBanner)
        .animation(.spring(response: 0.28, dampingFraction: 0.86), value: store.lastError)
    }

    private func toastStrip(
        tone: StatusTone,
        message: String,
        palette: GeminiPalette,
        actionTitle: String? = nil,
        action: (() -> Void)? = nil,
        dismiss: @escaping () -> Void
    ) -> some View {
        let accent = tone.color(in: palette)
        return HStack(spacing: 10) {
            Circle()
                .fill(accent)
                .frame(width: 7, height: 7)
            Text(message)
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(palette.textPrimary)
                .lineLimit(2)
            Spacer()
            if let actionTitle, let action {
                Button(actionTitle, action: action)
                    .buttonStyle(.geminiTonalCompact)
            }
            Button(action: dismiss) {
                Image(systemName: "xmark")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(palette.textTertiary)
                    .frame(width: 22, height: 22)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(palette.surfaceHero, in: Capsule())
        .overlay(Capsule().strokeBorder(palette.glassStroke, lineWidth: 0.6))
        .shadow(color: palette.cardShadowColor, radius: 10, x: 0, y: 3)
    }

    private func firstRunNoticeCard(palette: GeminiPalette, lang: ResolvedStudioLanguage) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center, spacing: 10) {
                Image(systemName: "info.circle.fill")
                    .font(.system(size: 15))
                    .foregroundStyle(palette.blue)
                Text(
                    lang.text(
                        zh: "使用前须知（仅提示一次）",
                        en: "Before You Start (Shown Once)"
                    )
                )
                .font(.system(size: 13.5, weight: .semibold))
                .foregroundStyle(palette.textPrimary)
                Spacer()
                Button {
                    withAnimation(.spring(response: 0.28, dampingFraction: 0.86)) {
                        firstRunNoticeDismissed = true
                        store.dismissFirstRunNotice()
                    }
                } label: {
                    Text(lang.text(zh: "知道了", en: "Got it"))
                }
                .buttonStyle(.geminiPrimaryCompact)
            }

            VStack(alignment: .leading, spacing: 5) {
                firstRunBullet(
                    lang.text(
                        zh: "非官方 Gemini Web 逆向工具，与 Google 无关，可能受 Google 服务条款影响；生产或合规场景请使用官方 Gemini / Vertex AI API。",
                        en: "Unofficial reverse-engineered Gemini Web session tool (not affiliated with Google; may violate Google ToS — use official Gemini/Vertex AI API for production/ToS-compliant workloads)."
                    ),
                    palette: palette
                )
                firstRunBullet(
                    lang.text(
                        zh: "100% 本地运行、零遥测上传 —— 会话 Cookie 与请求仅留在 127.0.0.1 本机。",
                        en: "100% local, zero telemetry — session cookies and requests stay on 127.0.0.1."
                    ),
                    palette: palette
                )
                firstRunBullet(
                    lang.text(
                        zh: "完全磁盘访问与辅助功能均为可选权限，仅用于本机按需刷新 Cookie 与自动批准。",
                        en: "Optional macOS permissions (Full Disk Access / Accessibility) are only used locally for on-demand cookie refresh and auto-approval."
                    ),
                    palette: palette
                )
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 13)
        .background(palette.surfaceHero, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(palette.glassStroke, lineWidth: 0.6)
        )
        .shadow(color: palette.cardShadowColor, radius: 10, x: 0, y: 3)
        .padding(.horizontal, 28)
        .padding(.bottom, 10)
    }

    private func firstRunBullet(_ text: String, palette: GeminiPalette) -> some View {
        HStack(alignment: .top, spacing: 7) {
            Text("•")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(palette.textTertiary)
            Text(text)
                .font(.system(size: 12))
                .foregroundStyle(palette.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var keyboardShortcutButtons: some View {
        Group {
            ForEach(SidebarDestination.allCases) { dest in
                if let key = dest.shortcutKey {
                    Button("") {
                        withAnimation(.spring(response: 0.28, dampingFraction: 0.86)) {
                            selection = dest
                        }
                    }
                    .keyboardShortcut(key, modifiers: .command)
                }
            }
        }
        .frame(width: 0, height: 0)
        .opacity(0)
        .accessibilityHidden(true)
    }

    @ViewBuilder
    private var detailView: some View {
        switch selection {
        case .overview:
            OverviewView(store: store, navigateTo: { dest in
                withAnimation(.spring(response: 0.28, dampingFraction: 0.86)) {
                    selection = dest
                }
            }, openGatewayTab: { tab in
                withAnimation(.spring(response: 0.28, dampingFraction: 0.86)) {
                    gatewayTab = tab
                    selection = .gateway
                }
            })
        case .connect:
            ConnectView(store: store, openModules: {
                withAnimation(.spring(response: 0.28, dampingFraction: 0.86)) {
                    gatewayTab = .service
                    selection = .gateway
                }
            })
        case .gateway:
            gatewayView(lang: resolvedLang)
        case .mcp:
            mcpView(lang: resolvedLang)
        case .approver:
            approverView(lang: resolvedLang)
        case .settings:
            SettingsView(store: store)
        }
    }

    private func gatewayView(lang: ResolvedStudioLanguage) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text(SidebarDestination.gateway.title(in: lang))
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(GeminiPalette(scheme: effectiveScheme).textPrimary)
                Spacer()
                Picker("", selection: $gatewayTab) {
                    ForEach(GatewayTab.allCases) { tab in
                        Text(tab.title(in: lang)).tag(tab)
                    }
                }
                .pickerStyle(.segmented)
                .frame(maxWidth: 320)
            }
            .frame(maxWidth: 860, alignment: .leading)
            .padding(.horizontal, 28)
            .padding(.top, 4)

            Group {
                switch gatewayTab {
                case .requests:
                    RequestsView(store: store, embedded: true, openServiceLogs: {
                        withAnimation(.spring(response: 0.28, dampingFraction: 0.86)) {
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
                            withAnimation(.spring(response: 0.28, dampingFraction: 0.86)) {
                                gatewayTab = .queue
                            }
                        },
                        openRequests: {
                            withAnimation(.spring(response: 0.28, dampingFraction: 0.86)) {
                                gatewayTab = .requests
                            }
                        }
                    )
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func mcpView(lang: ResolvedStudioLanguage) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text(SidebarDestination.mcp.title(in: lang))
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(GeminiPalette(scheme: effectiveScheme).textPrimary)
                Spacer()
                Picker("", selection: $mcpTab) {
                    ForEach(MCPTab.allCases) { tab in
                        Text(tab.title(in: lang)).tag(tab)
                    }
                }
                .pickerStyle(.segmented)
                .frame(maxWidth: 220)
            }
            .frame(maxWidth: 860, alignment: .leading)
            .padding(.horizontal, 28)
            .padding(.top, 4)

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
                            withAnimation(.spring(response: 0.28, dampingFraction: 0.86)) {
                                gatewayTab = .queue
                                selection = .gateway
                            }
                        }
                    )
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func approverView(lang: ResolvedStudioLanguage) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text(SidebarDestination.approver.title(in: lang))
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(GeminiPalette(scheme: effectiveScheme).textPrimary)
                Spacer()
            }
            .frame(maxWidth: 860, alignment: .leading)
            .padding(.horizontal, 28)
            .padding(.top, 4)

            ModulesView(
                store: store,
                scope: .approve,
                embeddedInWorkspace: true,
                openScheduler: {
                    withAnimation(.spring(response: 0.28, dampingFraction: 0.86)) {
                        gatewayTab = .queue
                        selection = .gateway
                    }
                }
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}
