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
                if !embeddedInWorkspace {
                    headerRow(snapshot: snap, palette: palette)
                }

                if snap == nil || (snap?.available == false && summary.total == 0) {
                    emptyStateCard(palette: palette)
                } else {
                    let cleanup = snap?.cleanupQueue ?? MCPCleanupSummary()
                    kpiRow(summary: summary, cleanup: cleanup, palette: palette)

                    if let snap {
                        bentoMiddleRow(snapshot: snap, cleanup: cleanup, palette: palette)
                    }

                    recentOperationsSection(operations: snap?.recentOperations ?? [], palette: palette)
                }
            }
            .frame(maxWidth: 960, alignment: .leading)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 28)
            .padding(.top, 14)
            .padding(.bottom, 28)
        }
        .task {
            await store.refreshMCPMonitor()
        }
    }

    private func headerRow(snapshot: MCPMonitorSnapshot?, palette: GeminiPalette) -> some View {
        let isLocal = snapshot?.sourceLabel.lowercased().contains("remote") != true
        let sourceText = isLocal
            ? lang.text(zh: "本地实时", en: "Local Live")
            : lang.text(zh: "远程网关", en: "Remote Gateway")

        return HStack(spacing: 10) {
            Text(lang.text(zh: "MCP 运行监控", en: "MCP Monitor"))
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(palette.textPrimary)

            InlineStatusDot(text: sourceText, tone: isLocal ? .accent : .positive)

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
                .shadow(color: palette.cardShadowColor, radius: colorScheme == .dark ? 10 : 6, x: 0, y: colorScheme == .dark ? 3 : 2)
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
                title: lang.text(zh: "总任务", en: "Total Tasks"),
                value: "\(summary.total)",
                subtitle: lang.text(zh: "已完成 \(summary.completed)", en: "\(summary.completed) completed"),
                symbol: "tray.full",
                tone: .accent,
                palette: palette
            )
            kpiTile(
                title: lang.text(zh: "进行中", en: "In Progress"),
                value: "\(activeCount)",
                subtitle: lang.text(zh: "运行 \(summary.running) · 待回读 \(summary.partial)", en: "\(summary.running) running · \(summary.partial) pending"),
                symbol: "bolt",
                tone: activeCount > 0 ? .warning : .neutral,
                palette: palette
            )
            kpiTile(
                title: lang.text(zh: "失败", en: "Failed"),
                value: "\(summary.failed)",
                subtitle: lang.text(zh: "已取消 \(summary.cancelled)", en: "\(summary.cancelled) cancelled"),
                symbol: "exclamationmark.triangle",
                tone: summary.failed > 0 ? .negative : .neutral,
                palette: palette
            )
            kpiTile(
                title: lang.text(zh: "会话清理", en: "Session Cleanup"),
                value: "\(cleanup.duePending) / \(cleanup.pending)",
                subtitle: lang.text(zh: "已归档 \(cleanup.completed)", en: "\(cleanup.completed) archived"),
                symbol: "sparkles",
                tone: cleanup.duePending > 0 ? .warning : .positive,
                palette: palette
            )
        }
    }

    private func kpiTile(
        title: String,
        value: String,
        subtitle: String,
        symbol: String,
        tone: StatusTone,
        palette: GeminiPalette
    ) -> some View {
        let accent = tone.color(in: palette)
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Text(title)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(palette.textSecondary)
                    .lineLimit(1)
                Spacer(minLength: 4)
                Image(systemName: symbol)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(tone == .neutral ? palette.textTertiary : accent)
                    .frame(width: 22, height: 22)
                    .background(palette.tintFill(for: tone), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            }
            Text(value)
                .font(.system(size: 22, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(palette.textPrimary)
            Text(subtitle)
                .font(.system(size: 11.5))
                .foregroundStyle(palette.textTertiary)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(palette.surface)
                .shadow(color: palette.cardShadowColor, radius: colorScheme == .dark ? 10 : 6, x: 0, y: colorScheme == .dark ? 3 : 2)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(palette.cardBorderGradient, lineWidth: 0.75)
        )
    }

    private func bentoMiddleRow(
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
        let isLocal = snapshot.sourceLabel.lowercased().contains("remote") != true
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
            title: lang.text(zh: "最近任务", en: "Recent Tasks"),
            trailing: {
                StudioSegmentedControl(
                    options: MCPOperationFilter.allCases,
                    selection: $operationFilter,
                    label: { $0.title(in: lang) },
                    compact: true
                )
            }
        ) {
            if filtered.isEmpty {
                Text(lang.text(zh: "当前筛选条件下无任务", en: "No matching MCP tasks"))
                    .font(.system(size: 12.5))
                    .foregroundStyle(palette.textTertiary)
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(filtered.enumerated()), id: \.element.id) { idx, op in
                        if idx > 0 {
                            Divider().overlay(palette.dividerSubtle)
                        }
                        operationRow(op, palette: palette)
                    }
                }
            }
        }
    }

    private func operationRow(_ op: MCPOperationItem, palette: GeminiPalette) -> some View {
        let stateTone = tone(forState: op.state)
        let stateColor = stateTone.color(in: palette)
        let stateLabel = localizedStateLabel(op.state)
        let phaseLabel = op.phase.flatMap { localizedPhaseLabel($0) }
        let errorLabel = op.errorCode.flatMap { localizedErrorLabel($0) }
        let timestamp = op.updatedAt ?? op.createdAt
        let artifactExists = op.artifactPath.map { FileManager.default.fileExists(atPath: $0) } ?? false

        let showPhase = phaseLabel.map { phase in
            phase.caseInsensitiveCompare(stateLabel) != .orderedSame
        } ?? false

        return HStack(alignment: .center, spacing: 12) {
            Circle()
                .fill(stateTone == .neutral ? palette.textTertiary : stateColor)
                .frame(width: 6, height: 6)

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 8) {
                    Text(localizedToolName(op.operation))
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(palette.textPrimary)
                    if let model = op.requestedModel, !model.isEmpty {
                        Text(model)
                            .font(.system(size: 11.5))
                            .foregroundStyle(palette.textSecondary)
                    }
                    Text(stateLabel)
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(stateTone == .neutral ? palette.textTertiary : stateColor)
                }

                HStack(spacing: 8) {
                    if showPhase, let phaseLabel {
                        Text(phaseLabel)
                    }
                    if let errorLabel {
                        Text(errorLabel)
                            .foregroundStyle(palette.negative)
                    }
                }
                .font(.system(size: 11.5))
                .foregroundStyle(palette.textTertiary)
            }

            Spacer()

            if let ts = timestamp {
                Text(relativeTimeString(epochSeconds: ts))
                    .font(.system(size: 11.5))
                    .monospacedDigit()
                    .foregroundStyle(palette.textTertiary)
            }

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
        .padding(.vertical, 9)
    }

    private func localizedToolName(_ raw: String) -> String {
        switch raw.lowercased() {
        case "gemini_generate_image": return lang.text(zh: "图像生成", en: "Image Generation")
        case "gemini_edit_image": return lang.text(zh: "图像编辑", en: "Image Editing")
        case "gemini_generate_music": return lang.text(zh: "音乐生成", en: "Music Generation")
        case "gemini_generate_video": return lang.text(zh: "视频生成", en: "Video Generation")
        case "gemini_deep_research", "gemini_research", "research": return lang.text(zh: "深度研究", en: "Deep Research")
        case "gemini_run_task": return lang.text(zh: "任务执行", en: "Task Execution")
        case "gemini_ask": return lang.text(zh: "智能问答", en: "Ask Gemini")
        case "gemini_check_quota": return lang.text(zh: "配额查询", en: "Quota Check")
        default: return raw
        }
    }

    private func localizedStateLabel(_ raw: String) -> String {
        switch raw.lowercased() {
        case "accepted": return lang.text(zh: "已受理", en: "Accepted")
        case "completed", "succeeded", "done": return lang.text(zh: "已完成", en: "Completed")
        case "running": return lang.text(zh: "运行中", en: "Running")
        case "partial": return lang.text(zh: "待回读", en: "Awaiting Readback")
        case "queued": return lang.text(zh: "排队中", en: "Queued")
        case "failed", "error": return lang.text(zh: "失败", en: "Failed")
        case "cancelled": return lang.text(zh: "已取消", en: "Cancelled")
        default: return raw
        }
    }

    private func localizedPhaseLabel(_ raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return nil }
        switch trimmed.lowercased() {
        case "generation_observed": return lang.text(zh: "已检测到生成中", en: "Generation observed")
        case "created": return lang.text(zh: "任务已创建", en: "Task created")
        case "pending": return lang.text(zh: "等待执行", en: "Pending")
        case "media_readback_paused": return lang.text(zh: "等待产物回读", en: "Paused for media readback")
        case "media_artifact_not_observed": return lang.text(zh: "未检测到生成产物", en: "No media artifact observed")
        case "completed", "done": return lang.text(zh: "已完成", en: "Completed")
        case "submitted": return lang.text(zh: "已提交", en: "Submitted")
        case "polling": return lang.text(zh: "轮询结果中", en: "Polling result")
        case "downloading": return lang.text(zh: "下载产物中", en: "Downloading output")
        default: return trimmed
        }
    }

    private func localizedErrorLabel(_ raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return nil }
        switch trimmed.lowercased() {
        case "media_artifact_not_observed": return lang.text(zh: "未检测到生成产物", en: "No media artifact observed")
        case "media_readback_paused": return lang.text(zh: "等待产物回读", en: "Paused for media readback")
        case "timeout": return lang.text(zh: "等待超时", en: "Timed out")
        case "rate_limited": return lang.text(zh: "触发限流", en: "Rate limited")
        case "auth_required": return lang.text(zh: "需要重新登录", en: "Authentication required")
        default: return trimmed
        }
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
