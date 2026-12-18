import GeminiWebCoreKit
import SwiftUI

enum SidebarDestination: String, CaseIterable, Identifiable {
    case overview
    case queue
    case modules
    case logs
    case permissions

    var id: String { rawValue }

    func title(in lang: ResolvedStudioLanguage) -> String {
        switch self {
        case .overview: return lang.text(zh: "概览", en: "Overview")
        case .queue: return lang.text(zh: "调度与队列", en: "Scheduler")
        case .modules: return lang.text(zh: "模块管理", en: "Modules")
        case .logs: return lang.text(zh: "日志与请求", en: "Logs & Requests")
        case .permissions: return lang.text(zh: "更新与权限", en: "Updates & Auth")
        }
    }

    var symbol: String {
        switch self {
        case .overview: return "sparkles.rectangle.stack"
        case .queue: return "slider.horizontal.3"
        case .modules: return "shippingbox"
        case .logs: return "text.alignleft"
        case .permissions: return "checkmark.shield"
        }
    }
}

struct ContentView: View {
    @Bindable var store: AppStore
    @State private var selection: SidebarDestination = .overview
    @State private var sidebarVisible: Bool = true
    @State private var hoveredNav: SidebarDestination?
    @AppStorage("geminiStudioAppearance") private var appearanceRaw: String = GeminiAppearanceMode.system.rawValue
    @AppStorage("geminiStudioLanguage") private var languageRaw: String = AppLanguageMode.system.rawValue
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
                    .frame(width: 234)
                    .background(palette.sidebar)
                    .transition(.move(edge: .leading).combined(with: .opacity))
            }

            ZStack(alignment: .top) {
                palette.canvas.ignoresSafeArea()
                GeminiAuroraBackdrop()

                VStack(spacing: 0) {
                    topBar(palette: palette, lang: lang)

                    if let banner = store.lastBanner {
                        toastStrip(
                            tone: .positive,
                            message: banner,
                            palette: palette,
                            dismiss: { store.clearBanner() }
                        )
                    }
                    if let err = store.lastError {
                        toastStrip(
                            tone: .warning,
                            message: err,
                            palette: palette,
                            dismiss: { store.clearError() }
                        )
                    }

                    detailView
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
        }
        .ignoresSafeArea(.container, edges: .top)
        .preferredColorScheme(appearanceMode.preferredColorScheme)
        .environment(\.studioLang, lang)
        .onAppear {
            store.setViewingLogs(selection == .logs)
        }
        .onChange(of: selection) { _, newSelection in
            store.setViewingLogs(newSelection == .logs)
            if newSelection == .modules || newSelection == .permissions {
                Task { await store.refreshModulesAndPermissions() }
            }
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
            .padding(.bottom, 18)

            // Full-capsule navigation rows
            VStack(spacing: 3) {
                ForEach(SidebarDestination.allCases) { item in
                    let isSelected = selection == item
                    let isHovered = hoveredNav == item
                    Button {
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
                            if item == .queue {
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
                            } else if item == .permissions, store.updateStatus?.updateAvailable == true {
                                Circle()
                                    .fill(palette.blue)
                                    .frame(width: 7, height: 7)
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
            }
            .padding(.horizontal, 10)

            Spacer()

            // Hot-Update Available Callout Pill
            if let upd = store.updateStatus, upd.updateAvailable {
                Button {
                    withAnimation(.spring(response: 0.28, dampingFraction: 0.86)) {
                        selection = .permissions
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

            // Compact Language + Appearance switchers
            VStack(spacing: 6) {
                HStack(spacing: 2) {
                    ForEach(AppLanguageMode.allCases) { mode in
                        let active = languageMode == mode
                        Button {
                            withAnimation(.spring(response: 0.25, dampingFraction: 0.86)) {
                                languageRaw = mode.rawValue
                            }
                        } label: {
                            HStack(spacing: 3) {
                                if mode == .system {
                                    Image(systemName: "globe")
                                        .font(.system(size: 10.5))
                                }
                                Text(mode.shortLabel(in: lang))
                                    .font(.system(size: 11, weight: active ? .medium : .regular))
                            }
                            .foregroundStyle(active ? palette.textStrong : palette.textSecondary)
                            .frame(maxWidth: .infinity)
                            .frame(height: 25)
                            .background(active ? palette.pillActive : Color.clear, in: Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(2.5)
                .background(palette.surfaceChip, in: Capsule())

                HStack(spacing: 2) {
                    ForEach(GeminiAppearanceMode.allCases) { mode in
                        let active = appearanceMode == mode
                        Button {
                            withAnimation(.spring(response: 0.25, dampingFraction: 0.86)) {
                                appearanceRaw = mode.rawValue
                            }
                        } label: {
                            HStack(spacing: 3.5) {
                                Image(systemName: mode.symbol)
                                    .font(.system(size: 10.5, weight: active ? .medium : .regular))
                                Text(mode.label(in: lang))
                                    .font(.system(size: 11, weight: active ? .medium : .regular))
                            }
                            .foregroundStyle(active ? palette.textStrong : palette.textSecondary)
                            .frame(maxWidth: .infinity)
                            .frame(height: 25)
                            .background(active ? palette.pillActive : Color.clear, in: Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(2.5)
                .background(palette.surfaceChip, in: Capsule())
            }
            .padding(.horizontal, 12)
            .padding(.bottom, 14)

            // Gemini.app-style bottom account / gateway footer
            let isDegraded = store.isGatewayOnline && (store.health?.isDegraded == true)
            let dotColor: Color = !store.isGatewayOnline ? palette.negative : (isDegraded ? palette.warning : palette.positive)
            let tierText = store.quota?.tier?.uppercased()

            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 10) {
                    ZStack {
                        Circle()
                            .fill(palette.surfaceChip)
                            .frame(width: 32, height: 32)
                        GeminiSparkleView(size: 15)
                        Circle()
                            .fill(dotColor)
                            .frame(width: 8, height: 8)
                            .overlay(Circle().stroke(palette.sidebar, lineWidth: 1.5))
                            .offset(x: 11, y: 11)
                    }

                    VStack(alignment: .leading, spacing: 1.5) {
                        Text(
                            !store.isGatewayOnline
                                ? lang.text(zh: "网关离线", en: "Gateway Offline")
                                : (isDegraded ? lang.text(zh: "网关降级", en: "Gateway Degraded") : lang.text(zh: "网关在线", en: "Gateway Online"))
                        )
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(palette.textPrimary)
                        .lineLimit(1)

                        HStack(spacing: 5) {
                            if let v = store.health?.version {
                                Text("v\(v)")
                            }
                            if let tier = tierText, !tier.isEmpty {
                                Text("·")
                                Text(tier)
                                    .foregroundStyle(palette.blue)
                            }
                        }
                        .font(.system(size: 11, weight: .regular))
                        .foregroundStyle(palette.textSecondary)
                    }
                    Spacer()
                }

                TimelineView(.periodic(from: .now, by: 5)) { context in
                    let rel = Formatters.relativeTime(store.lastUpdatedAt, relativeTo: context.date, lang: lang)
                    Text(lang.text(zh: "已同步 · \(rel)", en: "Synced · \(rel)"))
                        .font(.system(size: 10.5))
                        .foregroundStyle(palette.textTertiary)
                        .padding(.leading, 42)
                }
            }
            .padding(.horizontal, 14)
            .padding(.bottom, 16)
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
            }

            Spacer()

            // Native Gemini.app-style floating glass top-right control cluster
            HStack(spacing: 6) {
                Button {
                    Task { await store.refreshCookiesNow() }
                } label: {
                    if store.isRefreshingCookies {
                        ProgressView().controlSize(.small)
                            .frame(width: 28, height: 28)
                    } else {
                        Image(systemName: "key.radiowaves.forward")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(palette.textSecondary)
                            .frame(width: 28, height: 28)
                    }
                }
                .buttonStyle(.plain)
                .disabled(store.isRefreshingCookies)
                .help(lang.text(zh: "刷新浏览器 Cookie", en: "Refresh Browser Cookies"))

                Button {
                    Task { await store.refreshAll() }
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(palette.textSecondary)
                        .frame(width: 28, height: 28)
                }
                .buttonStyle(.plain)
                .help(lang.text(zh: "立即刷新状态", en: "Refresh Now"))
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 3)
            .background(palette.surfaceChip, in: Capsule())
            .overlay(Capsule().strokeBorder(palette.glassStroke, lineWidth: 0.5))

            StatusBadge(
                text: !store.isGatewayOnline
                    ? lang.text(zh: "离线", en: "Offline")
                    : (isDegraded ? lang.text(zh: "需关注", en: "Degraded") : lang.text(zh: "已连接", en: "Connected")),
                tone: !store.isGatewayOnline ? .negative : (isDegraded ? .warning : .positive)
            )
        }
        .padding(.horizontal, 28)
        .padding(.top, 14)
        .padding(.bottom, 8)
    }

    private func toastStrip(
        tone: StatusTone,
        message: String,
        palette: GeminiPalette,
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
        .padding(.horizontal, 28)
        .padding(.bottom, 10)
    }

    @ViewBuilder
    private var detailView: some View {
        switch selection {
        case .overview:
            OverviewView(store: store, navigateTo: { dest in
                withAnimation(.spring(response: 0.28, dampingFraction: 0.86)) {
                    selection = dest
                }
            })
        case .queue:
            QueueSchedulerView(store: store)
        case .modules:
            ModulesView(store: store, openScheduler: {
                withAnimation(.spring(response: 0.28, dampingFraction: 0.86)) {
                    selection = .queue
                }
            })
        case .logs:
            LogsView(store: store)
        case .permissions:
            PermissionsView(store: store)
        }
    }
}
