import AppKit
import GeminiWebCoreKit
import SwiftUI

extension ContentView {
    func topBar(palette: GeminiPalette, lang: ResolvedStudioLanguage) -> some View {
        let isDegraded = store.isGatewayOnline && (store.health?.isDegraded == true)
        let statusText = !store.isGatewayOnline ? lang.text(zh: "离线", en: "Offline") : (isDegraded ? lang.text(zh: "需关注", en: "Degraded") : lang.text(zh: "已连接", en: "Connected"))
        let dotColor = !store.isGatewayOnline ? palette.negative : (isDegraded ? palette.warning : palette.positive)

        return HStack(spacing: 10) {
            if !sidebarVisible {
                Button {
                    withAnimation(StudioMotion.spring(reduceMotion: reduceMotion, response: 0.32, dampingFraction: 0.84)) { sidebarVisible = true }
                } label: { Image(systemName: "sidebar.leading") }
                    .buttonStyle(GeminiIconCircleButtonStyle()).padding(.leading, 56)
                    .help(lang.text(zh: "展开侧边栏", en: "Show Sidebar")).accessibilityLabel(lang.text(zh: "展开侧边栏", en: "Show Sidebar"))
            }
            Text(selection.title(in: lang)).font(.system(size: 16, weight: .semibold)).foregroundStyle(palette.textPrimary).lineLimit(1)
            Spacer()

            if selection == .gateway {
                let liveQueueCount = (store.queue?.concurrency.active ?? 0) + (store.queue?.concurrency.queued ?? 0)
                StudioSegmentedControl(options: GatewayTab.allCases, selection: $gatewayTab, label: { $0.title(in: lang) }, badge: { ($0 == .queue && liveQueueCount > 0) ? liveQueueCount : nil })
            } else if selection == .mcp {
                StudioSegmentedControl(options: MCPTab.allCases, selection: $mcpTab, label: { $0.title(in: lang) })
                Button { Task { await store.refreshMCPMonitor() } } label: { Image(systemName: "arrow.clockwise") }
                    .buttonStyle(GeminiIconCircleButtonStyle()).help(lang.text(zh: "刷新 MCP 状态", en: "Refresh MCP"))
            } else if selection == .settings {
                StudioSegmentedControl(options: SettingsTab.allCases, selection: $settingsTab, label: { $0.title(in: lang) })
            }

            Button { showStatusPopover.toggle() } label: {
                HStack(spacing: 7) {
                    if store.isRefreshingCookies { ProgressView().controlSize(.mini) } else { Circle().fill(dotColor).frame(width: 7, height: 7) }
                    Text(statusText).font(.system(size: 12.5, weight: .medium)).foregroundStyle(palette.textPrimary).lineLimit(1)
                    Image(systemName: "chevron.down").font(.system(size: 9.5, weight: .semibold)).foregroundStyle(palette.textTertiary)
                }
                .padding(.horizontal, 12).frame(height: 30)
                .background(palette.surfaceHero, in: Capsule())
                .overlay(Capsule().strokeBorder(palette.glassStroke, lineWidth: 0.6))
                .contentShape(Capsule())
            }
            .buttonStyle(.plain).fixedSize()
            .popover(isPresented: $showStatusPopover, arrowEdge: .bottom) {
                VStack(alignment: .leading, spacing: 4) {
                    popoverMenuRow(title: lang.text(zh: "立即刷新状态", en: "Refresh Now"), symbol: "arrow.clockwise", palette: palette) {
                        showStatusPopover = false
                        Task { await store.refreshAll() }
                    }
                    popoverMenuRow(title: lang.text(zh: "刷新浏览器 Cookie", en: "Refresh Browser Cookies"), symbol: "key.radiowaves.forward", disabled: store.isRefreshingCookies, palette: palette) {
                        showStatusPopover = false
                        Task { await store.refreshCookiesNow() }
                    }
                    Divider().overlay(palette.dividerSubtle).padding(.vertical, 4)
                    popoverMenuRow(title: lang.text(zh: "复制脱敏诊断报告", en: "Copy Sanitized Diagnostics"), symbol: "doc.on.doc", palette: palette) {
                        showStatusPopover = false
                        NSPasteboard.copyString(store.sanitizedDiagnosticsReport())
                        store.showBanner(lang.text(zh: "已复制脱敏诊断报告", en: "Copied sanitized diagnostics report"))
                    }
                }.padding(8).frame(minWidth: 210)
            }
        }
        .padding(.horizontal, 24).frame(height: 48)
        .overlay(alignment: .bottom) { Rectangle().fill(palette.dividerSubtle).frame(height: 0.5) }
    }

    private func popoverMenuRow(title: String, symbol: String, disabled: Bool = false, palette: GeminiPalette, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 9) {
                Image(systemName: symbol).font(.system(size: 12)).foregroundStyle(palette.textSecondary).frame(width: 16)
                Text(title).font(.system(size: 12.5, weight: .medium)).foregroundStyle(disabled ? palette.textTertiary : palette.textPrimary).lineLimit(1)
                Spacer()
            }
            .padding(.horizontal, 10).padding(.vertical, 7).contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }.buttonStyle(.plain).disabled(disabled)
    }

    func floatingToastOverlay(palette: GeminiPalette, lang: ResolvedStudioLanguage) -> some View {
        VStack(alignment: .trailing, spacing: 8) {
            if let banner = store.lastBanner {
                toastStrip(tone: .positive, message: banner, palette: palette, dismiss: { store.clearBanner() })
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
            if let err = store.lastError {
                toastStrip(
                    tone: .warning, message: err, palette: palette,
                    actionTitle: (store.lastErrorRequiresSettings && selection != .settings) ? lang.text(zh: "前往设置", en: "Open Settings") : nil,
                    action: { withAnimation(StudioMotion.spring(reduceMotion: reduceMotion)) { selection = .settings } },
                    dismiss: { store.clearError() }
                ).transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .frame(maxWidth: 440, alignment: .trailing).padding(.top, 52).padding(.trailing, 24)
        .animation(StudioMotion.spring(reduceMotion: reduceMotion), value: store.lastBanner)
        .animation(StudioMotion.spring(reduceMotion: reduceMotion), value: store.lastError)
    }

    private func toastStrip(tone: StatusTone, message: String, palette: GeminiPalette, actionTitle: String? = nil, action: (() -> Void)? = nil, dismiss: @escaping () -> Void) -> some View {
        HStack(spacing: 10) {
            Circle().fill(tone.color(in: palette)).frame(width: 7, height: 7)
            Text(message).font(.system(size: 12.5, weight: .medium)).foregroundStyle(palette.textPrimary).lineLimit(2)
            Spacer()
            if let actionTitle, let action { Button(actionTitle, action: action).buttonStyle(.geminiTonalCompact) }
            Button(action: dismiss) {
                Image(systemName: "xmark").font(.system(size: 11, weight: .medium)).foregroundStyle(palette.textTertiary).frame(width: 22, height: 22)
            }.buttonStyle(.plain)
        }
        .padding(.horizontal, 16).padding(.vertical, 10)
        .background(palette.surfaceHero, in: Capsule())
        .overlay(Capsule().strokeBorder(palette.glassStroke, lineWidth: 0.6))
        .shadow(color: palette.cardShadowColor, radius: 10, x: 0, y: 3)
    }

    func firstRunNoticeCard(palette: GeminiPalette, lang: ResolvedStudioLanguage) -> some View {
        let bullets = [
            lang.text(zh: "非官方 Gemini Web 逆向工具，与 Google 无关，可能受 Google 服务条款影响；生产或合规场景请使用官方 Gemini / Vertex AI API。", en: "Unofficial reverse-engineered Gemini Web session tool (not affiliated with Google; may violate Google ToS — use official Gemini/Vertex AI API for production/ToS-compliant workloads)."),
            lang.text(zh: "100% 本地运行、零遥测上传 —— 会话 Cookie 与请求仅留在 127.0.0.1 本机。", en: "100% local, zero telemetry — session cookies and requests stay on 127.0.0.1."),
            lang.text(zh: "完全磁盘访问与辅助功能均为可选权限，仅用于本机按需刷新 Cookie 与自动批准。", en: "Optional macOS permissions (Full Disk Access / Accessibility) are only used locally for on-demand cookie refresh and auto-approval."),
        ]
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Image(systemName: "info.circle.fill").font(.system(size: 15)).foregroundStyle(palette.blue)
                Text(lang.text(zh: "使用前须知（仅提示一次）", en: "Before You Start (Shown Once)")).font(.system(size: 13.5, weight: .semibold)).foregroundStyle(palette.textPrimary)
                Spacer()
                Button(lang.text(zh: "知道了", en: "Got it")) {
                    withAnimation(StudioMotion.spring(reduceMotion: reduceMotion)) {
                        firstRunNoticeDismissed = true
                        store.dismissFirstRunNotice()
                    }
                }.buttonStyle(.geminiPrimaryCompact)
            }
            VStack(alignment: .leading, spacing: 5) {
                ForEach(bullets, id: \.self) { text in
                    HStack(alignment: .top, spacing: 7) {
                        Text("•").font(.system(size: 12, weight: .semibold)).foregroundStyle(palette.textTertiary)
                        Text(text).font(.system(size: 12)).foregroundStyle(palette.textSecondary).fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
        .padding(.horizontal, 16).padding(.vertical, 13)
        .background(palette.surfaceHero, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(palette.glassStroke, lineWidth: 0.6))
        .shadow(color: palette.cardShadowColor, radius: 10, x: 0, y: 3)
        .padding(.horizontal, 28).padding(.top, 12).padding(.bottom, 10)
    }

    var keyboardShortcutButtons: some View {
        Group {
            ForEach(SidebarDestination.allCases) { dest in
                if let key = dest.shortcutKey {
                    Button("") { withAnimation(StudioMotion.spring(reduceMotion: reduceMotion)) { selection = dest } }.keyboardShortcut(key, modifiers: .command)
                }
            }
        }.frame(width: 0, height: 0).opacity(0).accessibilityHidden(true)
    }

    func sidebarView(palette: GeminiPalette, lang: ResolvedStudioLanguage) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Spacer()
                Button {
                    withAnimation(StudioMotion.spring(reduceMotion: reduceMotion, response: 0.32, dampingFraction: 0.84)) { sidebarVisible.toggle() }
                } label: {
                    Image(systemName: "sidebar.leading").font(.system(size: 13.5)).foregroundStyle(palette.textTertiary).frame(width: 28, height: 28).contentShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                }.buttonStyle(.plain).help(lang.text(zh: "收起侧边栏", en: "Hide Sidebar")).accessibilityLabel(lang.text(zh: "收起侧边栏", en: "Hide Sidebar"))
            }.padding(.trailing, 12).frame(height: 48)

            HStack(spacing: 9) {
                GeminiSparkleView(size: 18)
                Text("Gemini Studio").font(.system(size: 15, weight: .semibold)).foregroundStyle(palette.textPrimary)
            }.padding(.horizontal, 16).padding(.bottom, 14)

            VStack(spacing: 3) { ForEach(SidebarDestination.topItems) { sidebarRow(item: $0, palette: palette, lang: lang) } }.padding(.horizontal, 10)
            Text(lang.text(zh: "服务", en: "Services")).font(.system(size: 11, weight: .medium)).foregroundStyle(palette.textTertiary).padding(.top, 14).padding(.horizontal, 14).padding(.bottom, 4)
            VStack(spacing: 3) { ForEach(SidebarDestination.serviceItems) { sidebarRow(item: $0, palette: palette, lang: lang) } }.padding(.horizontal, 10)
            Spacer()

            if let upd = store.updateStatus, upd.hasEffectiveUpdate {
                Button { withAnimation(StudioMotion.spring(reduceMotion: reduceMotion)) { selection = .settings } } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "arrow.down.circle.fill").font(.system(size: 13.5))
                        Text(upd.latestTag.map { lang.text(zh: "更新至 \($0)", en: "Update \($0)") } ?? lang.text(zh: "有新版本可用", en: "Update Available")).font(.system(size: 12.5, weight: .medium))
                        Spacer()
                        Image(systemName: "chevron.right").font(.system(size: 10.5, weight: .medium))
                    }.foregroundStyle(palette.onPrimary).padding(.horizontal, 13).frame(height: 34).background(palette.primaryFill, in: Capsule())
                }.buttonStyle(.plain).padding(.horizontal, 12).padding(.bottom, 10)
            }
            pinnedSettingsFooter(palette: palette, lang: lang).padding(.horizontal, 10).padding(.bottom, 12)
        }
    }

    private func sidebarRow(item: SidebarDestination, palette: GeminiPalette, lang: ResolvedStudioLanguage) -> some View {
        let isSelected = selection == item, isHovered = hoveredNav == item
        let needsAccess = item == .settings && store.permissions.map { !$0.accessibilityTrusted || !$0.chromeCookiesReadable } == true
        return Button { withAnimation(StudioMotion.spring(reduceMotion: reduceMotion)) { selection = item } } label: {
            HStack(spacing: 9) {
                Image(systemName: item.symbol).font(.system(size: 13, weight: isSelected ? .medium : .regular)).foregroundStyle(isSelected ? palette.pillActiveText : palette.textSecondary).frame(width: 18)
                Text(item.title(in: lang)).font(.system(size: 13, weight: isSelected ? .medium : .regular)).foregroundStyle(isSelected ? palette.pillActiveText : palette.textPrimary).lineLimit(1)
                Spacer()
                if item == .gateway {
                    let pending = (store.queue?.concurrency.active ?? 0) + (store.queue?.concurrency.queued ?? 0)
                    if pending > 0 { sidebarCountPill(pending, bg: palette.primaryFill, fg: palette.onPrimary) }
                } else if item == .mcp, let s = store.mcpMonitor?.operationsSummary, s.failed + s.running > 0 {
                    sidebarCountPill(s.failed + s.running, bg: s.failed > 0 ? palette.warning : palette.primaryFill, fg: s.failed > 0 ? .black : palette.onPrimary)
                } else if item == .approver, (store.runtimeConfig?.webTaskApprovalsEnabled ?? store.health?.webTaskApprovalsEnabled) == true {
                    Circle().fill(palette.positive).frame(width: 6, height: 6)
                } else if needsAccess {
                    Circle().fill(palette.warning).frame(width: 6, height: 6)
                }
            }
            .padding(.horizontal, 10).frame(height: 32)
            .background(isSelected ? palette.pillActive : (isHovered ? palette.surfaceHover.opacity(0.65) : .clear), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }.buttonStyle(.plain).onHover { hoveredNav = $0 ? item : (hoveredNav == item ? nil : hoveredNav) }
    }

    private func sidebarCountPill(_ count: Int, bg: Color, fg: Color) -> some View {
        Text("\(count)").font(.system(size: 10.5, weight: .medium)).monospacedDigit()
            .padding(.horizontal, 6.5).padding(.vertical, 1.5).background(bg, in: Capsule()).foregroundStyle(fg)
    }

    private func pinnedSettingsFooter(palette: GeminiPalette, lang: ResolvedStudioLanguage) -> some View {
        let isSelected = selection == .settings, isHovered = hoveredNav == .settings
        let isDegraded = store.isGatewayOnline && (store.health?.isDegraded == true)
        let dotColor = !store.isGatewayOnline ? palette.negative : (isDegraded ? palette.warning : palette.positive)
        let studioLabel = "v\(store.studioAppVersion)"
        let subtitle = !store.isGatewayOnline ? "\(studioLabel) · \(lang.text(zh: "离线", en: "Offline"))"
            : [studioLabel, store.quota?.tier?.uppercased()].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")

        return Button { withAnimation(StudioMotion.spring(reduceMotion: reduceMotion)) { selection = .settings } } label: {
            HStack(spacing: 10) {
                ZStack {
                    Circle().fill(palette.surfaceChip).frame(width: 30, height: 30)
                    GeminiSparkleView(size: 14)
                    Circle().fill(dotColor).frame(width: 7.5, height: 7.5).overlay(Circle().stroke(palette.sidebar, lineWidth: 1.5)).offset(x: 10, y: 10)
                }
                VStack(alignment: .leading, spacing: 1.5) {
                    Text(SidebarDestination.settings.title(in: lang)).font(.system(size: 12.5, weight: isSelected ? .semibold : .medium))
                        .foregroundStyle(isSelected ? palette.pillActiveText : palette.textPrimary).lineLimit(1).layoutPriority(1)
                    Text(subtitle).font(.system(size: 11)).foregroundStyle(palette.textTertiary).lineLimit(1).truncationMode(.tail)
                }.frame(maxWidth: .infinity, alignment: .leading)
                if store.updateStatus?.hasEffectiveUpdate == true { Circle().fill(palette.blue).frame(width: 7, height: 7) }
                else if let perms = store.permissions, (!perms.accessibilityTrusted || !perms.chromeCookiesReadable) { Circle().fill(palette.warning).frame(width: 7, height: 7) }
                else { Image(systemName: "gearshape").font(.system(size: 12.5)).foregroundStyle(isSelected ? palette.pillActiveText : palette.textTertiary) }
            }
            .padding(.horizontal, 10).padding(.vertical, 8)
            .background(isSelected ? palette.pillActive : (isHovered ? palette.surfaceChip.opacity(0.65) : .clear), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }.buttonStyle(.plain).onHover { hoveredNav = $0 ? .settings : (hoveredNav == .settings ? nil : hoveredNav) }
    }
}
