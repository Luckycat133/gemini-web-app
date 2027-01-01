import GeminiWebCoreKit
import SwiftUI

extension MCPMonitorView {
    func bentoMiddleRow(
        snapshot: MCPMonitorSnapshot,
        cleanup: MCPCleanupSummary,
        palette: GeminiPalette
    ) -> some View {
        HStack(alignment: .top, spacing: 14) {
            toolBreakdownCard(tools: snapshot.byTool, palette: palette)
            runtimeSummaryCard(snapshot: snapshot, cleanup: cleanup, palette: palette)
                .frame(width: 280)
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private func toolBreakdownCard(tools: [MCPToolBreakdown], palette: GeminiPalette) -> some View {
        let maxTotal = max(tools.map(\.total).max() ?? 1, 1)
        return SectionCard(
            title: lang.text(zh: "工具分布", en: "By Tool"),
            fillHeight: true
        ) {
            if tools.isEmpty {
                Text(lang.text(zh: "暂无工具统计", en: "No tool breakdown yet"))
                    .font(.system(size: 12.5))
                    .foregroundStyle(palette.textTertiary)
            } else {
                VStack(spacing: 11) {
                    ForEach(tools) { item in
                        VStack(alignment: .leading, spacing: 5) {
                            HStack(spacing: 8) {
                                Text(localizedToolName(item.operation))
                                    .font(.system(size: 13, weight: .medium))
                                    .foregroundStyle(palette.textPrimary)
                                Spacer()
                                if item.failed > 0 {
                                    Text(lang.text(
                                        zh: "完成 \(item.completed) · 失败 \(item.failed)",
                                        en: "\(item.completed) ok · \(item.failed) err"
                                    ))
                                    .font(.system(size: 11.5))
                                    .monospacedDigit()
                                    .foregroundStyle(palette.textTertiary)
                                } else if item.completed > 0 {
                                    Text(lang.text(
                                        zh: "完成 \(item.completed)",
                                        en: "\(item.completed) ok"
                                    ))
                                    .font(.system(size: 11.5))
                                    .monospacedDigit()
                                    .foregroundStyle(palette.textTertiary)
                                }
                                Text("\(item.total)")
                                    .font(.system(size: 12.5, weight: .semibold))
                                    .monospacedDigit()
                                    .foregroundStyle(palette.textPrimary)
                            }
                            let fraction = Double(item.total) / Double(maxTotal)
                            ProportionalBar(
                                fraction: fraction,
                                fill: palette.blue,
                                height: 4
                            )
                        }
                    }
                }
            }
        }
    }

    private func runtimeSummaryCard(
        snapshot: MCPMonitorSnapshot,
        cleanup: MCPCleanupSummary,
        palette: GeminiPalette
    ) -> some View {
        let isLocal = snapshot.sourceLabel.lowercased() == "local"
        let sourceText = isLocal
            ? lang.text(zh: "本地实时", en: "Local Live")
            : lang.text(zh: "远程网关", en: "Remote Gateway")
        let guardSummary: String = {
            if snapshot.activeCooldowns.isEmpty && snapshot.activeSlots.isEmpty {
                return lang.text(zh: "正常", en: "Normal")
            }
            let parts = snapshot.activeCooldowns.map { cd in
                lang.text(zh: "\(cd.mediaType) \(cd.remainingSeconds)s", en: "\(cd.mediaType) \(cd.remainingSeconds)s")
            } + snapshot.activeSlots.map { slot in
                "\(slot.mediaType) · \(slot.operationId)"
            }
            return parts.joined(separator: ", ")
        }()

        return SectionCard(
            title: lang.text(zh: "运行概览", en: "Runtime Summary"),
            fillHeight: true
        ) {
            VStack(spacing: 0) {
                summaryRow(
                    label: lang.text(zh: "数据源", en: "Data Source"),
                    palette: palette
                ) {
                    HStack(spacing: 6) {
                        Circle()
                            .fill(isLocal ? palette.positive : palette.blue)
                            .frame(width: 6, height: 6)
                        Text(sourceText)
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundStyle(palette.textPrimary)
                    }
                }
                Divider().overlay(palette.dividerSubtle)
                summaryRow(
                    label: lang.text(zh: "待清理会话", en: "Cleanup Pending"),
                    palette: palette
                ) {
                    Text("\(cleanup.duePending) / \(cleanup.pending)")
                        .font(.system(size: 12.5, weight: .medium))
                        .monospacedDigit()
                        .foregroundStyle(palette.textPrimary)
                }
                Divider().overlay(palette.dividerSubtle)
                summaryRow(
                    label: lang.text(zh: "已归档清理", en: "Cleanup Archived"),
                    palette: palette
                ) {
                    Text("\(cleanup.completed)")
                        .font(.system(size: 12.5, weight: .medium))
                        .monospacedDigit()
                        .foregroundStyle(palette.textPrimary)
                }
                Divider().overlay(palette.dividerSubtle)
                summaryRow(
                    label: lang.text(zh: "媒体保护", en: "Media Guard"),
                    palette: palette
                ) {
                    Text(guardSummary)
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(snapshot.activeCooldowns.isEmpty && snapshot.activeSlots.isEmpty ? palette.textSecondary : palette.warning)
                        .lineLimit(2)
                        .multilineTextAlignment(.trailing)
                }
            }
        }
    }

    private func summaryRow<Value: View>(
        label: String,
        palette: GeminiPalette,
        @ViewBuilder value: () -> Value
    ) -> some View {
        HStack(alignment: .center, spacing: 12) {
            Text(label)
                .font(.system(size: 12.5))
                .foregroundStyle(palette.textSecondary)
            Spacer(minLength: 8)
            value()
        }
        .padding(.vertical, 9)
    }
}
