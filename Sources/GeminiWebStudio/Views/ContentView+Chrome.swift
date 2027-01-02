import AppKit
import GeminiWebCoreKit
import SwiftUI

extension ContentView {
    func topBar(palette: GeminiPalette, lang: ResolvedStudioLanguage) -> some View {
        let isDegraded = store.isGatewayOnline && (store.health?.isDegraded == true)
        return HStack(spacing: 10) {
            if !sidebarVisible {
                Button {
                    withAnimation(StudioMotion.spring(reduceMotion: reduceMotion, response: 0.32, dampingFraction: 0.84)) {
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

            Text(selection.title(in: lang))
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(palette.textPrimary)
                .lineLimit(1)

            Spacer()

            if selection == .gateway {
                let liveQueueCount = (store.queue?.concurrency.active ?? 0) + (store.queue?.concurrency.queued ?? 0)
                StudioSegmentedControl(
                    options: GatewayTab.allCases,
                    selection: $gatewayTab,
                    label: { $0.title(in: lang) },
                    badge: { tab in
                        tab == .queue && liveQueueCount > 0 ? liveQueueCount : nil
                    }
                )
            } else if selection == .mcp {
                StudioSegmentedControl(
                    options: MCPTab.allCases,
                    selection: $mcpTab,
                    label: { $0.title(in: lang) }
                )

                Button {
                    Task { await store.refreshMCPMonitor() }
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .buttonStyle(GeminiIconCircleButtonStyle())
                .help(lang.text(zh: "刷新 MCP 状态", en: "Refresh MCP"))
            } else if selection == .settings {
                StudioSegmentedControl(
                    options: SettingsTab.allCases,
                    selection: $settingsTab,
                    label: { $0.title(in: lang) }
                )
            }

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
        .padding(.horizontal, 24)
        .frame(height: 48)
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(palette.dividerSubtle)
                .frame(height: 0.5)
        }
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
    func floatingToastOverlay(palette: GeminiPalette, lang: ResolvedStudioLanguage) -> some View {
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
                        withAnimation(StudioMotion.spring(reduceMotion: reduceMotion)) {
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
        .animation(StudioMotion.spring(reduceMotion: reduceMotion), value: store.lastBanner)
        .animation(StudioMotion.spring(reduceMotion: reduceMotion), value: store.lastError)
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

    func firstRunNoticeCard(palette: GeminiPalette, lang: ResolvedStudioLanguage) -> some View {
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
                    withAnimation(StudioMotion.spring(reduceMotion: reduceMotion)) {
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
        .padding(.top, 12)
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

    var keyboardShortcutButtons: some View {
        Group {
            ForEach(SidebarDestination.allCases) { dest in
                if let key = dest.shortcutKey {
                    Button("") {
                        withAnimation(StudioMotion.spring(reduceMotion: reduceMotion)) {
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
}
