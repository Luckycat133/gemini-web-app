import AppKit
import GeminiWebCoreKit
import SwiftUI

private enum MCPOperationFilter: String, CaseIterable, Identifiable {
    case all
    case active
    case issues
    case completed

    var id: String { rawValue }

    func title(in lang: ResolvedStudioLanguage) -> String {
        switch self {
        case .all: return lang.text(zh: "全部", en: "All")
        case .active: return lang.text(zh: "进行中", en: "Active")
        case .issues: return lang.text(zh: "异常", en: "Issues")
        case .completed: return lang.text(zh: "已完成", en: "Completed")
        }
    }
}

struct MCPMonitorView: View {
    let store: AppStore
    var embeddedInWorkspace: Bool = false
    @State private var operationFilter: MCPOperationFilter = .all
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.studioLang) private var lang

    private var snapshot: MCPMonitorSnapshot? {
        store.mcpMonitor
    }

    var body: some View {
        let palette = GeminiPalette(scheme: colorScheme)
        let snap = snapshot
        let summary = snap?.operationsSummary ?? MCPOperationsSummary()

        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                headerRow(snapshot: snap, palette: palette)

                if snap == nil || (snap?.available == false && summary.total == 0) {
                    emptyStateCard(palette: palette)
                } else {
                    kpiRow(summary: summary, cleanup: snap?.cleanupQueue ?? MCPCleanupSummary(), palette: palette)

                    if let snap, !snap.activeCooldowns.isEmpty || !snap.activeSlots.isEmpty {
                        activeMediaGuardBanner(snapshot: snap, palette: palette)
                    }

                    if let snap, !snap.byTool.isEmpty {
                        toolBreakdownCard(tools: snap.byTool, palette: palette)
                    }

                    recentOperationsSection(operations: snap?.recentOperations ?? [], palette: palette)
                }
            }
            .frame(maxWidth: 860, alignment: .leading)
            .padding(.horizontal, 28)
            .padding(.top, 4)
            .padding(.bottom, 24)
        }
        .task {
            await store.refreshMCPMonitor()
        }
    }

    private func headerRow(snapshot: MCPMonitorSnapshot?, palette: GeminiPalette) -> some View {
        let isLocal = snapshot?.sourceLabel.lowercased().contains("remote") != true
        let sourceText = isLocal
            ? lang.text(zh: "本地状态库", en: "Local DB")
            : lang.text(zh: "远程网关", en: "Remote Gateway")

        return HStack(spacing: 10) {
            if !embeddedInWorkspace {
                Text(lang.text(zh: "MCP 运行监控", en: "MCP Monitor"))
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(palette.textPrimary)
            }

            StatusBadge(text: sourceText, tone: isLocal ? .accent : .positive)

            Spacer()

            Button {
                Task { await store.refreshMCPMonitor() }
            } label: {
                Label(lang.text(zh: "刷新", en: "Refresh"), systemImage: "arrow.clockwise")
            }
            .buttonStyle(.geminiTonalCompact)
        }
    }

    private func emptyStateCard(palette: GeminiPalette) -> some View {
        ContentUnavailableView {
            Label(
                lang.text(zh: "暂无 MCP 任务记录", en: "No MCP Operations Yet"),
                systemImage: "puzzlepiece.extension"
            )
        } description: {
            Text(
                lang.text(
                    zh: "执行任意 MCP 工具后，任务统计、分布与产物将在此显示。",
                    en: "MCP operations will appear here once an MCP tool runs."
                )
            )
        } actions: {
            Button {
                Task { await store.refreshMCPMonitor() }
            } label: {
                Label(lang.text(zh: "立即刷新", en: "Refresh Now"), systemImage: "arrow.clockwise")
            }
            .buttonStyle(.geminiPrimaryCompact)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 28)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(palette.surface)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(palette.glassStroke, lineWidth: 0.5)
        )
    }

    private func kpiRow(
        summary: MCPOperationsSummary,
        cleanup: MCPCleanupSummary,
        palette: GeminiPalette
    ) -> some View {
        let activeCount = summary.running + summary.partial
        return LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 4), spacing: 12) {
            kpiTile(
                title: lang.text(zh: "MCP 任务", en: "MCP Tasks"),
                value: "\(summary.total)",
                subtitle: lang.text(zh: "已完成 \(summary.completed)", en: "\(summary.completed) completed"),
                tone: .accent,
                palette: palette
            )
            kpiTile(
                title: lang.text(zh: "进行中 / 部分完成", en: "Active / Partial"),
                value: "\(activeCount)",
                subtitle: lang.text(zh: "运行 \(summary.running) · 部分 \(summary.partial)", en: "\(summary.running) running · \(summary.partial) partial"),
                tone: activeCount > 0 ? .warning : .neutral,
                palette: palette
            )
            kpiTile(
                title: lang.text(zh: "失败", en: "Failed"),
                value: "\(summary.failed)",
                subtitle: lang.text(zh: "已取消 \(summary.cancelled)", en: "\(summary.cancelled) cancelled"),
                tone: summary.failed > 0 ? .negative : .neutral,
                palette: palette
            )
            kpiTile(
                title: lang.text(zh: "远端清理队列", en: "Cleanup Queue"),
                value: "\(cleanup.duePending) / \(cleanup.pending)",
                subtitle: lang.text(zh: "已完成 \(cleanup.completed)", en: "\(cleanup.completed) completed"),
                tone: cleanup.duePending > 0 ? .warning : .neutral,
                palette: palette
            )
        }
    }

    private func kpiTile(
        title: String,
        value: String,
        subtitle: String,
        tone: StatusTone,
        palette: GeminiPalette
    ) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(palette.textSecondary)
                .lineLimit(1)
            Text(value)
                .font(.system(size: 20, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(tone == .neutral ? palette.textPrimary : tone.color(in: palette))
            Text(subtitle)
                .font(.system(size: 11.5))
                .foregroundStyle(palette.textTertiary)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(palette.surface)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(palette.glassStroke, lineWidth: 0.5)
        )
    }

    private func activeMediaGuardBanner(snapshot: MCPMonitorSnapshot, palette: GeminiPalette) -> some View {
        SectionCard(
            title: lang.text(zh: "媒体冷却与槽位保护", en: "Active Media Guard"),
            trailing: {
                InlineStatusDot(text: lang.text(zh: "保护中", en: "Guarded"), tone: .warning)
            }
        ) {
            VStack(alignment: .leading, spacing: 8) {
                if !snapshot.activeCooldowns.isEmpty {
                    HStack(spacing: 10) {
                        ForEach(snapshot.activeCooldowns) { cd in
                            InlineStatusDot(
                                text: lang.text(
                                    zh: "\(cd.mediaType): \(cd.remainingSeconds) 秒",
                                    en: "\(cd.mediaType): \(cd.remainingSeconds)s"
                                ),
                                tone: .warning
                            )
                        }
                    }
                }
                if !snapshot.activeSlots.isEmpty {
                    HStack(spacing: 10) {
                        ForEach(snapshot.activeSlots) { slot in
                            Text("\(slot.mediaType) · \(slot.operationId)")
                                .font(.system(size: 12, design: .monospaced))
                                .foregroundStyle(palette.textSecondary)
                        }
                    }
                }
            }
        }
    }

    private func toolBreakdownCard(tools: [MCPToolBreakdown], palette: GeminiPalette) -> some View {
        let maxTotal = max(tools.map(\.total).max() ?? 1, 1)
        return SectionCard(title: lang.text(zh: "工具调用分布", en: "Tool Breakdown")) {
            VStack(spacing: 10) {
                ForEach(tools) { item in
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(item.operation)
                                .font(.system(size: 12.5, weight: .medium, design: .monospaced))
                                .foregroundStyle(palette.textPrimary)
                            Spacer()
                            Text(lang.text(
                                zh: "完成 \(item.completed) · 部分 \(item.partial) · 失败 \(item.failed)",
                                en: "\(item.completed) ok · \(item.partial) partial · \(item.failed) err"
                            ))
                            .font(.system(size: 11.5))
                            .monospacedDigit()
                            .foregroundStyle(palette.textSecondary)
                        }
                        let fraction = max(0.03, min(1.0, Double(item.total) / Double(maxTotal)))
                        ProgressView(value: fraction)
                            .progressViewStyle(.linear)
                            .tint(item.failed > 0 ? palette.warning : palette.blue)
                            .scaleEffect(y: 0.85, anchor: .center)
                    }
                }
            }
        }
    }

    private func recentOperationsSection(operations: [MCPOperationItem], palette: GeminiPalette) -> some View {
        let filtered = operations.filter { op in
            let state = op.state.lowercased()
            switch operationFilter {
            case .all: return true
            case .active: return state == "running" || state == "partial" || state == "queued"
            case .issues: return state == "failed" || state == "error" || state == "cancelled"
            case .completed: return state == "completed" || state == "succeeded" || state == "done"
            }
        }

        return SectionCard(
            title: lang.text(zh: "最近 MCP 任务", en: "Recent MCP Tasks"),
            trailing: {
                Picker("", selection: $operationFilter) {
                    ForEach(MCPOperationFilter.allCases) { filter in
                        Text(filter.title(in: lang)).tag(filter)
                    }
                }
                .pickerStyle(.segmented)
                .frame(width: 240)
            }
        ) {
            if filtered.isEmpty {
                Text(lang.text(zh: "当前筛选条件下无任务", en: "No matching MCP tasks"))
                    .font(.system(size: 12.5))
                    .foregroundStyle(palette.textTertiary)
            } else {
                VStack(spacing: 8) {
                    ForEach(filtered) { op in
                        operationRow(op, palette: palette)
                    }
                }
            }
        }
    }

    private func operationRow(_ op: MCPOperationItem, palette: GeminiPalette) -> some View {
        let stateTone = tone(forState: op.state)
        let timestamp = op.updatedAt ?? op.createdAt
        let artifactExists = op.artifactPath.map { FileManager.default.fileExists(atPath: $0) } ?? false

        return HStack(alignment: .center, spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 8) {
                    Text(op.operation)
                        .font(.system(size: 12.5, weight: .semibold, design: .monospaced))
                        .foregroundStyle(palette.textPrimary)
                    if let model = op.requestedModel, !model.isEmpty {
                        Text(model)
                            .font(.system(size: 11.5))
                            .foregroundStyle(palette.textSecondary)
                    }
                    StatusBadge(text: op.state, tone: stateTone)
                }
                HStack(spacing: 8) {
                    if let phase = op.phase, !phase.isEmpty {
                        Text(phase)
                    }
                    if let err = op.errorCode, !err.isEmpty {
                        Text(err)
                            .foregroundStyle(palette.negative)
                    }
                    if let ts = timestamp {
                        Text(relativeTimeString(epochSeconds: ts))
                    }
                }
                .font(.system(size: 11.5))
                .foregroundStyle(palette.textTertiary)
            }

            Spacer()

            if artifactExists, let path = op.artifactPath {
                Button {
                    NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
                } label: {
                    Image(systemName: "folder")
                        .font(.system(size: 12))
                }
                .buttonStyle(.geminiGhost)
                .help(lang.text(zh: "在访达中显示", en: "Reveal in Finder"))
            }
        }
        .padding(.vertical, 6)
        .padding(.horizontal, 10)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(palette.surfaceChip.opacity(0.45))
        )
    }

    private func tone(forState raw: String) -> StatusTone {
        switch raw.lowercased() {
        case "completed", "succeeded", "done": return .positive
        case "running", "partial", "queued": return .warning
        case "failed", "error", "cancelled": return .negative
        default: return .neutral
        }
    }

    private func relativeTimeString(epochSeconds: Double) -> String {
        let elapsed = max(0, Int(Date().timeIntervalSince1970 - epochSeconds))
        if elapsed < 60 {
            return lang.text(zh: "\(elapsed) 秒前", en: "\(elapsed)s ago")
        }
        if elapsed < 3600 {
            return lang.text(zh: "\(elapsed / 60) 分钟前", en: "\(elapsed / 60)m ago")
        }
        return lang.text(zh: "\(elapsed / 3600) 小时前", en: "\(elapsed / 3600)h ago")
    }
}
