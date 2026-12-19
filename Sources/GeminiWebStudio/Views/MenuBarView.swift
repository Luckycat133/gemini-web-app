import AppKit
import GeminiWebCoreKit
import SwiftUI

struct MenuBarView: View {
    @Bindable var store: AppStore
    @AppStorage("geminiStudioAppearance") private var appearanceRaw: String = GeminiAppearanceMode.system.rawValue
    @AppStorage("geminiStudioLanguage") private var languageRaw: String = AppLanguageMode.system.rawValue
    @Environment(\.openWindow) private var openWindow
    @Environment(\.colorScheme) private var systemColorScheme

    private var appearanceMode: GeminiAppearanceMode {
        GeminiAppearanceMode(rawValue: appearanceRaw) ?? .system
    }

    private var resolvedLang: ResolvedStudioLanguage {
        (AppLanguageMode(rawValue: languageRaw) ?? .system).resolved()
    }

    private var effectiveScheme: ColorScheme {
        appearanceMode.preferredColorScheme ?? systemColorScheme
    }

    var body: some View {
        let palette = GeminiPalette(scheme: effectiveScheme)
        let lang = resolvedLang
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                GeminiSparkleView(size: 20)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Gemini Studio")
                        .font(.system(size: 14.5, weight: .medium))
                        .foregroundStyle(palette.textPrimary)
                    Text(store.gatewayBaseURL)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(palette.textSecondary)
                }
                Spacer()
                let isDegraded = store.isGatewayOnline && (store.health?.isDegraded == true)
                StatusBadge(
                    text: !store.isGatewayOnline
                        ? lang.text(zh: "离线", en: "Offline")
                        : (isDegraded ? lang.text(zh: "需关注", en: "Degraded") : lang.text(zh: "在线", en: "Online")),
                    tone: !store.isGatewayOnline ? .negative : (isDegraded ? .warning : .positive)
                )
            }

            if let upd = store.updateStatus, upd.hasEffectiveUpdate {
                Button {
                    openWindow(id: "dashboard")
                    NSApp.activate(ignoringOtherApps: true)
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "arrow.down.circle.fill")
                        Text(
                            upd.latestTag.map { lang.text(zh: "发现新版本 \($0)", en: "Update \($0) Available") }
                                ?? lang.text(zh: "有新版本可用", en: "Update Available")
                        )
                        .font(.system(size: 12.5, weight: .medium))
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.system(size: 10.5, weight: .medium))
                    }
                    .foregroundStyle(palette.onPrimary)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(palette.primaryFill, in: Capsule())
                }
                .buttonStyle(.plain)
            }

            HStack(spacing: 10) {
                let conc = store.queue?.concurrency ?? store.health?.concurrency
                miniStat(
                    label: lang.text(zh: "并发 / 排队", en: "Active / Queue"),
                    value: conc.map {
                        lang.text(zh: "\($0.active)/\($0.max) · 排\($0.queued)", en: "\($0.active)/\($0.max) · \($0.queued)q")
                    } ?? "—",
                    palette: palette
                )
                miniStat(
                    label: lang.text(zh: "粘性命中", en: "Sticky Hit"),
                    value: store.stats.map { Formatters.percent($0.totals.stickyHitRate) } ?? "—",
                    palette: palette
                )
                miniStat(
                    label: lang.text(zh: "总请求数", en: "Requests"),
                    value: store.stats.map { "\($0.totals.requestsTotal)" } ?? "—",
                    palette: palette
                )
            }
            .padding(14)
            .background(palette.surface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .strokeBorder(palette.glassStroke, lineWidth: 0.6)
            )
            .shadow(color: palette.cardShadowColor, radius: 10, x: 0, y: 2)

            if !store.modules.isEmpty {
                VStack(spacing: 8) {
                    ForEach(store.modules.filter { $0.kind != .mcp }) { mod in
                        HStack {
                            Image(systemName: mod.kind.symbolName)
                                .foregroundStyle(palette.textSecondary)
                                .frame(width: 18)
                            Text(localizedModuleName(mod.kind, lang: lang))
                                .font(.system(size: 13))
                                .foregroundStyle(palette.textPrimary)
                            Spacer()
                            if store.mutatingModules.contains(mod.kind) {
                                ProgressView().controlSize(.small)
                            } else if mod.state == .running {
                                Button(lang.text(zh: "停止", en: "Stop")) {
                                    Task { await store.performModuleAction(mod.kind, action: .stop) }
                                }
                                .buttonStyle(.geminiTonalCompact)
                            } else if mod.binaryInstalled {
                                Button(lang.text(zh: "启动", en: "Start")) {
                                    Task { await store.performModuleAction(mod.kind, action: .start) }
                                }
                                .buttonStyle(.geminiPrimaryCompact)
                            } else {
                                Button(lang.text(zh: "安装", en: "Install")) {
                                    Task { await store.installModuleCLI(mod.kind) }
                                }
                                .buttonStyle(.geminiTonalCompact)
                            }
                        }
                    }
                }
                .padding(.horizontal, 4)
            }

            VStack(spacing: 8) {
                Button {
                    Task { await store.refreshCookiesNow() }
                } label: {
                    HStack {
                        Image(systemName: "key.radiowaves.forward")
                        Text(
                            store.isRefreshingCookies
                                ? lang.text(zh: "正在刷新 Cookie…", en: "Refreshing Cookies…")
                                : lang.text(zh: "立即刷新 Cookie", en: "Refresh Cookies Now")
                        )
                        Spacer()
                    }
                }
                .buttonStyle(.geminiTonal)
                .disabled(store.isRefreshingCookies)

                Button {
                    openWindow(id: "dashboard")
                    NSApp.activate(ignoringOtherApps: true)
                } label: {
                    HStack {
                        Image(systemName: "macwindow")
                        Text(lang.text(zh: "打开 Studio", en: "Open Studio"))
                        Spacer()
                    }
                }
                .buttonStyle(.geminiPrimary)
            }

            HStack {
                TimelineView(.periodic(from: .now, by: 5)) { context in
                    let rel = Formatters.relativeTime(store.lastUpdatedAt, relativeTo: context.date, lang: lang)
                    Text(lang.text(zh: "已同步 · \(rel)", en: "Synced \(rel)"))
                        .font(.system(size: 11))
                        .foregroundStyle(palette.textTertiary)
                }
                Spacer()
                Button(lang.text(zh: "检查更新", en: "Check Updates")) {
                    Task { await store.checkForUpdates(silent: false) }
                }
                .buttonStyle(.plain)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(palette.blue)
                .disabled(store.isCheckingUpdates)

                Text("·")
                    .font(.system(size: 11))
                    .foregroundStyle(palette.textTertiary)

                Button(lang.text(zh: "退出", en: "Quit")) {
                    NSApp.terminate(nil)
                }
                .buttonStyle(.plain)
                .font(.system(size: 11.5))
                .foregroundStyle(palette.textSecondary)
            }
        }
        .padding(16)
        .frame(width: 328)
        .background(palette.canvas)
        .preferredColorScheme(appearanceMode.preferredColorScheme)
        .environment(\.studioLang, lang)
    }

    private func localizedModuleName(_ kind: ModuleKind, lang: ResolvedStudioLanguage) -> String {
        switch kind {
        case .api: return lang.text(zh: "API 网关", en: "API Gateway")
        case .mcp: return lang.text(zh: "MCP 服务", en: "MCP Server")
        case .approve: return lang.text(zh: "Mac 自动批准器", en: "Mac Auto-Approver")
        }
    }

    private func miniStat(label: String, value: String, palette: GeminiPalette) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(.system(size: 10.5))
                .foregroundStyle(palette.textTertiary)
            Text(value)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(palette.textPrimary)
                .monospacedDigit()
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
