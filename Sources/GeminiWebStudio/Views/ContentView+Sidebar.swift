import AppKit
import GeminiWebCoreKit
import SwiftUI

extension ContentView {
    func sidebarView(palette: GeminiPalette, lang: ResolvedStudioLanguage) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            // Top bar inset aligned with macOS traffic lights (48pt height matching topBar)
            HStack {
                Spacer()
                Button {
                    withAnimation(StudioMotion.spring(reduceMotion: reduceMotion, response: 0.32, dampingFraction: 0.84)) {
                        sidebarVisible.toggle()
                    }
                } label: {
                    Image(systemName: "sidebar.leading")
                        .font(.system(size: 13.5, weight: .regular))
                        .foregroundStyle(palette.textTertiary)
                        .frame(width: 28, height: 28)
                        .contentShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                }
                .buttonStyle(.plain)
                .help(lang.text(zh: "收起侧边栏", en: "Hide Sidebar"))
                .accessibilityLabel(lang.text(zh: "收起侧边栏", en: "Hide Sidebar"))
            }
            .padding(.trailing, 12)
            .frame(height: 48)

            // Native Gemini.app wordmark lockup
            HStack(spacing: 9) {
                GeminiSparkleView(size: 18)
                Text("Gemini Studio")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(palette.textPrimary)
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 14)

            // Primary navigation group (top, no section header — matching Gemini.app)
            VStack(spacing: 3) {
                ForEach(SidebarDestination.topItems) { item in
                    sidebarRow(item: item, palette: palette, lang: lang)
                }
            }
            .padding(.horizontal, 10)

            Text(lang.text(zh: "服务", en: "Services"))
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(palette.textTertiary)
                .padding(.top, 14)
                .padding(.horizontal, 14)
                .padding(.bottom, 4)

            VStack(spacing: 3) {
                ForEach(SidebarDestination.serviceItems) { item in
                    sidebarRow(item: item, palette: palette, lang: lang)
                }
            }
            .padding(.horizontal, 10)

            Spacer()

            // Hot-Update Available Callout Pill
            if let upd = store.updateStatus, upd.hasEffectiveUpdate {
                Button {
                    withAnimation(StudioMotion.spring(reduceMotion: reduceMotion)) {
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
            withAnimation(StudioMotion.spring(reduceMotion: reduceMotion)) {
                selection = item
            }
        } label: {
            HStack(spacing: 9) {
                Image(systemName: item.symbol)
                    .font(.system(size: 13, weight: isSelected ? .medium : .regular))
                    .foregroundStyle(isSelected ? palette.pillActiveText : palette.textSecondary)
                    .frame(width: 18)
                Text(item.title(in: lang))
                    .font(.system(size: 13, weight: isSelected ? .medium : .regular))
                    .foregroundStyle(isSelected ? palette.pillActiveText : palette.textPrimary)
                    .lineLimit(1)
                Spacer()
                if item == .gateway {
                    let pending = (store.queue?.concurrency.active ?? 0) + (store.queue?.concurrency.queued ?? 0)
                    if pending > 0 {
                        Text("\(pending)")
                            .font(.system(size: 10.5, weight: .medium))
                            .monospacedDigit()
                            .padding(.horizontal, 6.5)
                            .padding(.vertical, 1.5)
                            .background(palette.primaryFill, in: Capsule())
                            .foregroundStyle(palette.onPrimary)
                    }
                } else if item == .mcp {
                    let summary = store.mcpMonitor?.operationsSummary
                    let issuesOrRunning = (summary?.failed ?? 0) + (summary?.running ?? 0)
                    if issuesOrRunning > 0 {
                        Text("\(issuesOrRunning)")
                            .font(.system(size: 10.5, weight: .medium))
                            .monospacedDigit()
                            .padding(.horizontal, 6.5)
                            .padding(.vertical, 1.5)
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
                            .frame(width: 6, height: 6)
                    }
                } else if needsAccessAttention {
                    Circle()
                        .fill(palette.warning)
                        .frame(width: 6, height: 6)
                }
            }
            .padding(.horizontal, 10)
            .frame(height: 32)
            .background(
                (isSelected ? palette.pillActive : (isHovered ? palette.surfaceHover.opacity(0.65) : Color.clear)),
                in: RoundedRectangle(cornerRadius: 8, style: .continuous)
            )
            .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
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
            withAnimation(StudioMotion.spring(reduceMotion: reduceMotion)) {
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
}
