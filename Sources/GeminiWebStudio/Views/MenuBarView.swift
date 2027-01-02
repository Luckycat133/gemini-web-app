import AppKit
import GeminiWebCoreKit
import SwiftUI

struct MenuBarView: View {
    @Bindable var store: AppStore
    @AppStorage("geminiStudioAppearance") private var appearanceRaw: String = GeminiAppearanceMode.system.rawValue
    @AppStorage("geminiStudioLanguage") private var languageRaw: String = AppLanguageMode.system.rawValue
    @State private var copiedEndpoint = false
    @State private var copyResetTask: Task<Void, Never>? = nil
    @Environment(\.openWindow) private var openWindow
    @Environment(\.colorScheme) private var systemColorScheme
    let forcedAppearance: GeminiAppearanceMode?

    init(store: AppStore, forcedAppearance: GeminiAppearanceMode? = nil) {
        self.store = store
        self.forcedAppearance = forcedAppearance
    }

    private var appearanceMode: GeminiAppearanceMode { forcedAppearance ?? GeminiAppearanceMode(rawValue: appearanceRaw) ?? .system }
    private var resolvedLang: ResolvedStudioLanguage { (AppLanguageMode(rawValue: languageRaw) ?? .system).resolved() }
    private var effectiveScheme: ColorScheme { appearanceMode.preferredColorScheme ?? systemColorScheme }
    private var serviceModules: [ModuleStatus] { store.modules.filter { $0.kind != .mcp } }

    var body: some View {
        let palette = GeminiPalette(scheme: effectiveScheme)
        let lang = resolvedLang
        let status = MenuBarStatusSummary.evaluate(isGatewayOnline: store.isGatewayOnline, health: store.health, queue: store.queue)
        ZStack(alignment: .top) {
            palette.canvas
            if effectiveScheme == .dark {
                RadialGradient(colors: [palette.glowPeak.opacity(0.32), palette.glowSecondary.opacity(0.12), .clear], center: .top, startRadius: 10, endRadius: 240).allowsHitTesting(false)
            }
            VStack(alignment: .leading, spacing: 12) {
                headerRow(palette: palette, lang: lang, status: status)
                if let upd = store.updateStatus, upd.hasEffectiveUpdate { updateBanner(upd: upd, palette: palette, lang: lang) }
                if status.iconState == .offline || status.iconState == .degraded { attentionStrip(palette: palette, lang: lang, status: status) }
                kpiStrip(palette: palette, lang: lang)
                endpointBar(palette: palette, lang: lang)
                if !serviceModules.isEmpty { servicesCard(palette: palette, lang: lang) }
                primaryActions(palette: palette, lang: lang)
                footerRow(palette: palette, lang: lang)
            }.padding(16)
        }
        .frame(width: 344)
        .task { await store.refreshMenuBarTelemetry() }
        .onDisappear { copyResetTask?.cancel(); copyResetTask = nil }
        .environment(\.colorScheme, effectiveScheme).preferredColorScheme(appearanceMode.preferredColorScheme).environment(\.studioLang, lang)
    }

    private func headerRow(palette: GeminiPalette, lang: ResolvedStudioLanguage, status: MenuBarStatusSummary) -> some View {
        let parts: [String] = [
            store.health.map { "v\($0.version)" },
            store.quota?.tier.flatMap { $0.isEmpty ? nil : $0.uppercased() },
            store.health.flatMap { $0.processSessionModels.isEmpty ? nil : lang.text(zh: "\($0.processSessionModels.count) 模型", en: "\($0.processSessionModels.count) models") },
        ].compactMap { $0 }
        let metaLine = !store.isGatewayOnline ? lang.text(zh: "本地网关未运行", en: "Local gateway stopped") : (parts.isEmpty ? store.gatewayBaseURL : parts.joined(separator: " · "))
        let (badgeText, badgeTone): (String, StatusTone) = switch status.iconState {
        case .offline: (lang.text(zh: "离线", en: "Offline"), .negative)
        case .degraded: (lang.text(zh: "需关注", en: "Degraded"), .warning)
        case .onlineBusy: (lang.text(zh: "运行中", en: "Active"), .accent)
        case .onlineIdle: (lang.text(zh: "在线", en: "Online"), .positive)
        }
        return HStack(spacing: 10) {
            ZStack {
                RoundedRectangle(cornerRadius: 10, style: .continuous).fill(palette.surface).frame(width: 34, height: 34)
                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(palette.glassStroke, lineWidth: 0.5))
                GeminiSparkleView(size: 19)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text("Gemini Web Studio").font(.system(size: 13.5, weight: .semibold)).foregroundStyle(palette.textStrong).lineLimit(1)
                Text(metaLine).font(.system(size: 11)).foregroundStyle(palette.textSecondary).lineLimit(1).truncationMode(.tail)
            }
            Spacer(minLength: 6)
            StatusBadge(text: badgeText, tone: badgeTone)
        }
    }

    private func updateBanner(upd: AppUpdateStatus, palette: GeminiPalette, lang: ResolvedStudioLanguage) -> some View {
        Button { openWindow(id: "dashboard"); NSApp.activate(ignoringOtherApps: true) } label: {
            HStack(spacing: 8) {
                Image(systemName: "arrow.down.circle.fill").font(.system(size: 13))
                Text(upd.latestTag.map { lang.text(zh: "发现新版本 \($0)", en: "Update \($0) Available") } ?? lang.text(zh: "有新版本可用", en: "Update Available")).font(.system(size: 12, weight: .medium))
                Spacer()
                Image(systemName: "chevron.right").font(.system(size: 10, weight: .semibold))
            }.foregroundStyle(palette.onPrimary).padding(.horizontal, 12).frame(height: 32).background(palette.primaryFill, in: Capsule())
        }.buttonStyle(.plain)
    }

    private func attentionStrip(palette: GeminiPalette, lang: ResolvedStudioLanguage, status: MenuBarStatusSummary) -> some View {
        let apiMod = store.modules.first { $0.kind == .api }, apiBusy = store.mutatingModules.contains(.api)
        let title = status.iconState == .offline ? lang.text(zh: "本地网关已离线", en: "Local gateway offline")
            : (status.authNeedsAttention ? lang.text(zh: "会话 Cookie 需刷新", en: "Session cookies need refresh")
                : (store.health?.degradedReasons?.first.map { OverviewView.localizedDegradedReason($0, lang: lang) } ?? lang.text(zh: "网关状态降级", en: "Gateway degraded")))
        let accent = status.iconState == .offline ? palette.negative : palette.warning
        return HStack(spacing: 8) {
            Image(systemName: status.iconState == .offline ? "bolt.slash.circle.fill" : "exclamationmark.triangle.fill").font(.system(size: 13)).foregroundStyle(accent)
            Text(title).font(.system(size: 12, weight: .medium)).foregroundStyle(palette.textPrimary).lineLimit(1)
            Spacer(minLength: 4)
            if status.iconState == .offline && apiMod?.binaryInstalled == true {
                Button { Task { await store.performModuleAction(.api, action: .start) } } label: {
                    if apiBusy { ProgressView().controlSize(.small) } else { Text(lang.text(zh: "启动", en: "Start")) }
                }.buttonStyle(.geminiPrimaryCompact).disabled(apiBusy)
            } else if status.authNeedsAttention {
                Button { Task { await store.refreshCookiesNow() } } label: {
                    if store.isRefreshingCookies { ProgressView().controlSize(.small) } else { Text(lang.text(zh: "刷新", en: "Refresh")) }
                }.buttonStyle(.geminiPrimaryCompact).disabled(store.isRefreshingCookies)
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
        .background(palette.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(accent.opacity(0.35), lineWidth: 0.75))
    }

    private func kpiStrip(palette: GeminiPalette, lang: ResolvedStudioLanguage) -> some View {
        let conc = store.queue?.concurrency ?? store.health?.concurrency
        let activeVal = conc.map { $0.queued > 0 ? lang.text(zh: "\($0.active)/\($0.max) · 排\($0.queued)", en: "\($0.active)/\($0.max) · \($0.queued)q") : "\($0.active) / \($0.max)" } ?? "—"
        let reqSub = store.stats.map { s in
            s.totals.requestsFailed > 0 ? lang.text(zh: "\(s.totals.requestsFailed) 失败", en: "\(s.totals.requestsFailed) err")
                : lang.text(zh: "缓存 \(Formatters.percent(s.totals.stickyHitRate))", en: "\(Formatters.percent(s.totals.stickyHitRate)) hit")
        }
        let latencyVal = (store.stats?.totals.requestsTotal ?? 0) > 0 ? store.stats.map { Formatters.duration(ms: $0.totals.avgLatencyMs) } ?? "—" : "—"
        let latencySub = (store.stats?.totals.avgTtftMs ?? 0) > 0 ? "TTFT \(Formatters.duration(ms: store.stats!.totals.avgTtftMs!))" : store.stats.map { Formatters.uptime($0.uptimeSeconds) }
        return HStack(spacing: 0) {
            kpiCell(label: lang.text(zh: "并发 / 排队", en: "Active"), value: activeVal, sub: conc.map { $0.queued > 0 ? lang.text(zh: "排队中", en: "queued") : lang.text(zh: "空闲槽位", en: "slots") }, palette: palette)
            Rectangle().fill(palette.dividerSubtle).frame(width: 0.5).padding(.vertical, 8)
            kpiCell(label: lang.text(zh: "总请求", en: "Requests"), value: store.stats.map { "\($0.totals.requestsTotal)" } ?? "—", sub: reqSub, subAccent: (store.stats?.totals.requestsFailed ?? 0) > 0 ? palette.warning : nil, palette: palette)
            Rectangle().fill(palette.dividerSubtle).frame(width: 0.5).padding(.vertical, 8)
            kpiCell(label: lang.text(zh: "平均延迟", en: "Avg Latency"), value: latencyVal, sub: latencySub, subAccent: (store.stats?.totals.avgTtftMs ?? 0) > 0 ? palette.blue : nil, palette: palette)
        }.fixedSize(horizontal: false, vertical: true).padding(.vertical, 10).studioSurface(palette, cornerRadius: 12, elevated: false)
    }

    private func kpiCell(label: String, value: String, sub: String?, subAccent: Color? = nil, palette: GeminiPalette) -> some View {
        VStack(alignment: .leading, spacing: 2.5) {
            Text(label).font(.system(size: 10.5, weight: .medium)).foregroundStyle(palette.textTertiary).lineLimit(1)
            Text(value).font(.system(size: 14, weight: .semibold)).foregroundStyle(palette.textPrimary).monospacedDigit().lineLimit(1).minimumScaleFactor(0.82)
            if let sub, !sub.isEmpty { Text(sub).font(.system(size: 10)).foregroundStyle(subAccent ?? palette.textTertiary).monospacedDigit().lineLimit(1) }
        }.padding(.horizontal, 12).frame(maxWidth: .infinity, alignment: .leading)
    }

    private func endpointBar(palette: GeminiPalette, lang: ResolvedStudioLanguage) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "network").font(.system(size: 11.5)).foregroundStyle(palette.textTertiary)
            Text(store.gatewayBaseURL).font(.system(size: 11.5, design: .monospaced)).foregroundStyle(palette.textSecondary).lineLimit(1).truncationMode(.middle)
            Spacer(minLength: 4)
            Button {
                NSPasteboard.copyString(store.gatewayBaseURL)
                copiedEndpoint = true
                copyResetTask?.cancel()
                copyResetTask = Task { try? await Task.sleep(for: .seconds(1.5)); if !Task.isCancelled { copiedEndpoint = false } }
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: copiedEndpoint ? "checkmark" : "doc.on.doc").font(.system(size: 10.5, weight: .medium))
                    Text(copiedEndpoint ? lang.text(zh: "已复制", en: "Copied") : lang.text(zh: "复制", en: "Copy")).font(.system(size: 11, weight: .medium))
                }.foregroundStyle(copiedEndpoint ? palette.positive : palette.textSecondary).padding(.horizontal, 8).padding(.vertical, 4).background(palette.surfaceChip, in: Capsule())
            }.buttonStyle(.plain).accessibilityLabel(copiedEndpoint ? lang.text(zh: "已复制网关地址", en: "Gateway URL copied") : lang.text(zh: "复制网关地址", en: "Copy gateway URL"))
        }.padding(.horizontal, 12).padding(.vertical, 7).studioSurface(palette, cornerRadius: 8, elevated: false)
    }

    private func servicesCard(palette: GeminiPalette, lang: ResolvedStudioLanguage) -> some View {
        VStack(spacing: 0) {
            ForEach(Array(serviceModules.enumerated()), id: \.element.id) { idx, mod in
                if idx > 0 { Rectangle().fill(palette.dividerSubtle).frame(height: 0.5).padding(.horizontal, 12) }
                let dotColor: Color = switch mod.state { case .running: palette.positive; case .configured: palette.blue; case .stopped: palette.warning; case .notInstalled: palette.textTertiary }
                let name = switch mod.kind { case .api: lang.text(zh: "API 网关", en: "API Gateway"); case .mcp: lang.text(zh: "MCP 服务", en: "MCP Server"); case .approve: lang.text(zh: "Mac 自动批准器", en: "Mac Auto-Approver") }
                let sub = switch mod.state {
                case .running: [lang.text(zh: "运行中", en: "Running"), mod.pid.map { "PID \($0)" }].compactMap { $0 }.joined(separator: " · ")
                case .stopped: lang.text(zh: "已停止", en: "Stopped")
                case .configured: lang.text(zh: "已就绪", en: "Ready")
                case .notInstalled: lang.text(zh: "未安装", en: "Not installed")
                }
                HStack(spacing: 9) {
                    Circle().fill(dotColor).frame(width: 6.5, height: 6.5)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(name).font(.system(size: 12.5, weight: .medium)).foregroundStyle(palette.textPrimary).lineLimit(1)
                        Text(sub).font(.system(size: 10.5)).foregroundStyle(palette.textTertiary).monospacedDigit().lineLimit(1)
                    }
                    Spacer(minLength: 6)
                    if store.mutatingModules.contains(mod.kind) { ProgressView().controlSize(.small) }
                    else if mod.state == .running { Button(lang.text(zh: "停止", en: "Stop")) { Task { await store.performModuleAction(mod.kind, action: .stop) } }.buttonStyle(.geminiTonalCompact) }
                    else if mod.binaryInstalled { Button(lang.text(zh: "启动", en: "Start")) { Task { await store.performModuleAction(mod.kind, action: .start) } }.buttonStyle(.geminiPrimaryCompact) }
                    else { Button(lang.text(zh: "安装", en: "Install")) { Task { await store.installModuleCLI(mod.kind) } }.buttonStyle(.geminiTonalCompact) }
                }.padding(.horizontal, 12).padding(.vertical, 9)
            }
        }.studioSurface(palette, cornerRadius: 12, elevated: false)
    }

    private func primaryActions(palette: GeminiPalette, lang: ResolvedStudioLanguage) -> some View {
        HStack(spacing: 8) {
            Button { Task { await store.refreshCookiesNow() } } label: {
                HStack(spacing: 5) {
                    if store.isRefreshingCookies { ProgressView().controlSize(.small) } else { Image(systemName: "key.radiowaves.forward").font(.system(size: 11.5)) }
                    Text(store.isRefreshingCookies ? lang.text(zh: "刷新中…", en: "Refreshing…") : lang.text(zh: "刷新 Cookie", en: "Cookies")).lineLimit(1)
                }.frame(maxWidth: .infinity)
            }.buttonStyle(.geminiTonal).disabled(store.isRefreshingCookies)

            Button { openWindow(id: "dashboard"); NSApp.activate(ignoringOtherApps: true) } label: {
                HStack(spacing: 5) {
                    Image(systemName: "macwindow").font(.system(size: 11.5))
                    Text(lang.text(zh: "打开 Studio", en: "Open Studio")).lineLimit(1)
                }.frame(maxWidth: .infinity)
            }.buttonStyle(.geminiPrimary)
        }
    }

    private func footerRow(palette: GeminiPalette, lang: ResolvedStudioLanguage) -> some View {
        HStack(spacing: 6) {
            TimelineView(.periodic(from: .now, by: 5)) { context in
                let rel = Formatters.relativeTime(store.lastUpdatedAt, relativeTo: context.date, lang: lang)
                Text(lang.text(zh: "已同步 · \(rel)", en: "Synced \(rel)")).font(.system(size: 11)).foregroundStyle(palette.textTertiary)
            }
            Spacer()
            Button(lang.text(zh: "检查更新", en: "Check Updates")) { Task { await store.checkForUpdates(silent: false) } }.buttonStyle(.plain).font(.system(size: 11, weight: .medium)).foregroundStyle(palette.blue).disabled(store.isCheckingUpdates)
            Text("·").font(.system(size: 11)).foregroundStyle(palette.textTertiary)
            Button(lang.text(zh: "退出", en: "Quit")) { NSApp.terminate(nil) }.buttonStyle(.plain).font(.system(size: 11)).foregroundStyle(palette.textSecondary)
        }.padding(.top, 2)
    }
}
