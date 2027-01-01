import GeminiWebCoreKit
import SwiftUI

extension ApproverWorkspaceView {
    func webTaskApproverCard(palette: GeminiPalette) -> some View {
        let snap = store.stats?.webTaskApprovals ?? store.health?.webTaskApprovals
        let isOnline = store.isGatewayOnline
        let enabled = store.runtimeConfig?.webTaskApprovalsEnabled
            ?? snap?.enabled
            ?? store.health?.webTaskApprovalsEnabled
            ?? false
        let watcherRunning = store.runtimeConfig?.taskApprovalWatcherRunning
            ?? snap?.watcherRunning
            ?? store.health?.taskApprovalWatcherRunning
            ?? false
        let preferConv = store.runtimeConfig?.taskPreferConversationAllow
            ?? snap?.preferConversationAllow
            ?? store.health?.taskPreferConversationAllow
            ?? true

        let badgeLabel: String = {
            if !isOnline { return lang.text(zh: "网关离线", en: "Gateway Offline") }
            if enabled && watcherRunning { return lang.text(zh: "监听中", en: "Watching") }
            if enabled { return lang.text(zh: "已启用（空闲）", en: "Enabled (Idle)") }
            return lang.text(zh: "已暂停", en: "Paused")
        }()
        let tone: StatusTone = {
            if !isOnline { return .neutral }
            if snap?.lastError != nil { return .warning }
            return (enabled && watcherRunning) ? .positive : .neutral
        }()

        return SectionCard(
            title: lang.text(zh: "网页任务自动批准", en: "Web Task Auto-Approver"),
            subtitle: lang.text(zh: "由本地 API 网关托管监听", en: "Managed by local API Gateway"),
            fillHeight: true,
            trailing: {
                StatusBadge(text: badgeLabel, tone: tone)
            }
        ) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 10) {
                    metricCell(
                        title: lang.text(zh: "活跃任务", en: "Active"),
                        value: snap.map { "\($0.activeTasks)" } ?? "—",
                        palette: palette
                    )
                    metricCell(
                        title: lang.text(zh: "本次批准", en: "Approved"),
                        value: snap.map { "\($0.approvedTotal)" } ?? "—",
                        palette: palette
                    )
                    metricCell(
                        title: lang.text(zh: "上次扫描", en: "Last Scan"),
                        value: snap?.lastScanAt.map { Formatters.clockTime($0) } ?? "—",
                        palette: palette
                    )
                }

                Divider().overlay(palette.dividerSubtle)

                VStack(spacing: 0) {
                    StudioToggleRow(
                        title: lang.text(zh: "启用网页任务自动批准", en: "Enable Web Task Auto-Approval"),
                        isOn: Binding(
                            get: { enabled },
                            set: { newValue in
                                Task {
                                    await store.updateGatewayConfig(
                                        GatewayConfigPatch(webTaskApprovalsEnabled: newValue)
                                    )
                                }
                            }
                        ),
                        disabled: !isOnline || store.isSavingConfig
                    )
                    Divider().overlay(palette.dividerSubtle)
                    StudioToggleRow(
                        title: lang.text(zh: "优先“在此对话中允许”", en: "Prefer \"Allow in this conversation\""),
                        isOn: Binding(
                            get: { preferConv },
                            set: { newValue in
                                Task {
                                    await store.updateGatewayConfig(
                                        GatewayConfigPatch(taskPreferConversationAllow: newValue)
                                    )
                                }
                            }
                        ),
                        disabled: !isOnline || store.isSavingConfig
                    )
                }

                Spacer(minLength: 2)

                if let recent = snap?.recentApprovals, !recent.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(lang.text(zh: "近期批准", en: "Recent Approvals"))
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(palette.textTertiary)
                        HStack(spacing: 6) {
                            ForEach(recent.prefix(3)) { item in
                                StatusBadge(text: item.chatId, tone: .positive)
                            }
                        }
                    }
                } else {
                    Text(lang.text(zh: "暂无近期批准记录", en: "No recent approvals yet"))
                        .font(.system(size: 12))
                        .foregroundStyle(palette.textTertiary)
                }

                if let lastErr = snap?.lastError, !lastErr.isEmpty {
                    InlineStatusDot(text: lastErr, tone: .warning)
                }
            }
        }
    }

    private func metricCell(title: String, value: String, palette: GeminiPalette) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(palette.textTertiary)
            Text(value)
                .font(.system(size: 15, weight: .semibold, design: .monospaced))
                .monospacedDigit()
                .foregroundStyle(palette.textPrimary)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(palette.surfaceElevated, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(palette.glassStroke.opacity(0.6), lineWidth: 0.75)
        )
    }
}
