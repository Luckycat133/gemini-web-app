import AppKit
import GeminiWebCoreKit
import SwiftUI

enum MCPOperationFilter: String, CaseIterable, Identifiable {
    case all, active, issues, completed
    var id: String { rawValue }
    func title(in lang: ResolvedStudioLanguage) -> String {
        switch self {
        case .all: lang.text(zh: "全部", en: "All")
        case .active: lang.text(zh: "进行中", en: "Active")
        case .issues: lang.text(zh: "异常", en: "Issues")
        case .completed: lang.text(zh: "已完成", en: "Completed")
        }
    }
}

struct MCPMonitorView: View {
    let store: AppStore
    @State private var operationFilter: MCPOperationFilter = .all
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.studioLang) private var lang

    private var snapshot: MCPMonitorSnapshot? { store.mcpMonitor }
    private var isLocalSource: Bool { (snapshot?.sourceLabel.lowercased() ?? "local") == "local" }

    var body: some View {
        let palette = GeminiPalette(scheme: colorScheme)
        let snap = snapshot
        let summary = snap?.operationsSummary ?? MCPOperationsSummary()

        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if snap == nil || (snap?.available == false && summary.total == 0) {
                    ContentUnavailableView {
                        Label(lang.text(zh: "暂无 MCP 任务记录", en: "No MCP Operations Yet"), systemImage: "puzzlepiece.extension")
                    } description: {
                        Text(lang.text(zh: "执行任意 MCP 工具后，任务统计、分布与产物将在此显示。", en: "MCP operations will appear here once an MCP tool runs."))
                    } actions: {
                        Button { Task { await store.refreshMCPMonitor() } } label: {
                            Label(lang.text(zh: "立即刷新", en: "Refresh Now"), systemImage: "arrow.clockwise")
                        }.buttonStyle(.geminiPrimaryCompact)
                    }
                    .frame(maxWidth: .infinity).padding(.vertical, 28)
                    .studioSurface(palette, cornerRadius: 14, elevated: false)
                } else {
                    let cleanup = snap?.cleanupQueue ?? MCPCleanupSummary()
                    kpiRow(summary: summary, cleanup: cleanup)
                    if let snap { middleRow(snapshot: snap, cleanup: cleanup, palette: palette) }
                    recentOperationsSection(operations: snap?.recentOperations ?? [], palette: palette)
                }
            }
            .frame(maxWidth: 960, alignment: .leading).frame(maxWidth: .infinity)
            .padding(.horizontal, 28).padding(.top, 14).padding(.bottom, 28)
        }
        .task { await store.refreshMCPMonitor() }
    }

    private func kpiRow(summary: MCPOperationsSummary, cleanup: MCPCleanupSummary) -> some View {
        let activeCount = summary.running + summary.partial
        let cleanupSub = cleanup.retained > 0
            ? lang.text(zh: "已归档 \(cleanup.completed) · 保留 \(cleanup.retained)", en: "\(cleanup.completed) archived · \(cleanup.retained) retained")
            : lang.text(zh: "已归档 \(cleanup.completed)", en: "\(cleanup.completed) archived")
        return LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 4), spacing: 12) {
            StudioMetricTile(label: lang.text(zh: "总任务", en: "Total Tasks"), value: "\(summary.total)", caption: lang.text(zh: "已完成 \(summary.completed)", en: "\(summary.completed) completed"), symbol: "tray.full", tone: .accent)
            StudioMetricTile(label: lang.text(zh: "进行中", en: "In Progress"), value: "\(activeCount)", caption: lang.text(zh: "运行 \(summary.running) · 待回读 \(summary.partial)", en: "\(summary.running) running · \(summary.partial) pending"), symbol: "bolt", tone: activeCount > 0 ? .warning : .neutral)
            StudioMetricTile(label: lang.text(zh: "失败", en: "Failed"), value: "\(summary.failed)", caption: lang.text(zh: "已取消 \(summary.cancelled)", en: "\(summary.cancelled) cancelled"), symbol: "exclamationmark.triangle", tone: summary.failed > 0 ? .negative : .neutral)
            StudioMetricTile(label: lang.text(zh: "会话清理", en: "Session Cleanup"), value: "\(cleanup.duePending) / \(cleanup.pending)", caption: cleanupSub, symbol: "sparkles", tone: cleanup.duePending > 0 ? .warning : .positive)
        }
    }

    private func middleRow(snapshot: MCPMonitorSnapshot, cleanup: MCPCleanupSummary, palette: GeminiPalette) -> some View {
        let maxTotal = max(snapshot.byTool.map(\.total).max() ?? 1, 1)
        let isLocal = snapshot.sourceLabel.lowercased() == "local"
        let guardSummary: String = (snapshot.activeCooldowns.isEmpty && snapshot.activeSlots.isEmpty)
            ? lang.text(zh: "正常", en: "Normal")
            : (snapshot.activeCooldowns.map { lang.text(zh: "\($0.mediaType) \($0.remainingSeconds)s", en: "\($0.mediaType) \($0.remainingSeconds)s") }
               + snapshot.activeSlots.map { "\($0.mediaType) · \($0.operationId)" }).joined(separator: ", ")
        let archivedText = cleanup.retained > 0
            ? lang.text(zh: "\(cleanup.completed) · 保留 \(cleanup.retained)", en: "\(cleanup.completed) · \(cleanup.retained) retained")
            : "\(cleanup.completed)"

        return HStack(alignment: .top, spacing: 14) {
            SectionCard(title: lang.text(zh: "工具分布", en: "By Tool"), fillHeight: true) {
                if snapshot.byTool.isEmpty {
                    Text(lang.text(zh: "暂无工具统计", en: "No tool breakdown yet")).font(.system(size: 12.5)).foregroundStyle(palette.textTertiary)
                } else {
                    VStack(spacing: 11) {
                        ForEach(snapshot.byTool) { item in
                            let active = item.running + item.partial
                            VStack(alignment: .leading, spacing: 5) {
                                HStack(spacing: 8) {
                                    Text(localizedToolName(item.operation)).font(.system(size: 13, weight: .medium)).foregroundStyle(palette.textPrimary)
                                    Spacer()
                                    if active > 0 || item.failed > 0 || item.completed > 0 {
                                        Text(toolBreakdownText(item: item, active: active)).font(.system(size: 11.5)).monospacedDigit().foregroundStyle(palette.textTertiary)
                                    }
                                    Text("\(item.total)").font(.system(size: 12.5, weight: .semibold)).monospacedDigit().foregroundStyle(palette.textPrimary)
                                }
                                ProportionalBar(fraction: Double(item.total) / Double(maxTotal), fill: palette.blue, height: 4)
                            }
                        }
                    }
                }
            }

            SectionCard(title: lang.text(zh: "运行概览", en: "Runtime Summary"), fillHeight: true) {
                let rows: [(String, String, Color?)] = [
                    (lang.text(zh: "数据源", en: "Data Source"), isLocal ? lang.text(zh: "本地实时", en: "Local Live") : lang.text(zh: "远程网关", en: "Remote Gateway"), isLocal ? palette.positive : palette.blue),
                    (lang.text(zh: "待清理会话", en: "Cleanup Pending"), "\(cleanup.duePending) / \(cleanup.pending)", nil),
                    (lang.text(zh: "已归档清理", en: "Cleanup Archived"), archivedText, nil),
                    (lang.text(zh: "产物文件", en: "Artifacts"), "\(snapshot.artifactsTotal)", nil),
                    (lang.text(zh: "挂载会话", en: "Attached Chats"), "\(snapshot.macAttachedTaskChats)", nil),
                    (lang.text(zh: "批准认领", en: "Approval Claims"), "\(snapshot.webApprovalClaims)", nil),
                    (lang.text(zh: "媒体保护", en: "Media Guard"), guardSummary, snapshot.activeCooldowns.isEmpty && snapshot.activeSlots.isEmpty ? palette.textSecondary : palette.warning),
                ]
                VStack(spacing: 9) {
                    ForEach(Array(rows.enumerated()), id: \.offset) { idx, row in
                        if idx > 0 { Divider().overlay(palette.dividerSubtle) }
                        StudioKeyValueRow(label: row.0, value: row.1, valueColor: row.2)
                    }
                }
            }
            .frame(width: 280)
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private func recentOperationsSection(operations: [MCPOperationItem], palette: GeminiPalette) -> some View {
        let filtered = operations.filter { op in
            let s = op.state.lowercased()
            switch operationFilter {
            case .all: return true
            case .active: return ["running", "partial", "queued", "pending", "accepted"].contains(s)
            case .issues: return ["failed", "error", "cancelled", "canceled"].contains(s)
            case .completed: return ["completed", "succeeded", "done"].contains(s)
            }
        }
        return SectionCard(
            title: lang.text(zh: "最近任务", en: "Recent Tasks"),
            trailing: { StudioSegmentedControl(options: MCPOperationFilter.allCases, selection: $operationFilter, label: { $0.title(in: lang) }, compact: true) }
        ) {
            if filtered.isEmpty {
                Text(lang.text(zh: "当前筛选条件下无任务", en: "No matching MCP tasks")).font(.system(size: 12.5)).foregroundStyle(palette.textTertiary)
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(filtered.enumerated()), id: \.element.id) { idx, op in
                        if idx > 0 { Divider().overlay(palette.dividerSubtle) }
                        operationRow(op, palette: palette)
                    }
                }
            }
        }
    }

    private func operationRow(_ op: MCPOperationItem, palette: GeminiPalette) -> some View {
        let stateTone = tone(forState: op.state)
        let stateColor = stateTone.color(in: palette)
        let stateLabel = localizedState(op.state)
        let phaseLabel = op.phase.flatMap(localizedPhase)
        let errorLabel = op.errorCode.flatMap(localizedError)
        let showPhase = phaseLabel.map { $0.caseInsensitiveCompare(stateLabel) != .orderedSame } ?? false
        let artifactExists = isLocalSource && (op.artifactPath.map { FileManager.default.fileExists(atPath: $0) } ?? false)

        return HStack(spacing: 12) {
            Circle().fill(stateTone == .neutral ? palette.textTertiary : stateColor).frame(width: 6, height: 6)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 8) {
                    Text(localizedToolName(op.operation)).font(.system(size: 13, weight: .medium)).foregroundStyle(palette.textPrimary)
                    if let m = op.requestedModel, !m.isEmpty { Text(m).font(.system(size: 11.5)).foregroundStyle(palette.textSecondary) }
                    Text(stateLabel).font(.system(size: 11.5, weight: .medium)).foregroundStyle(stateTone == .neutral ? palette.textTertiary : stateColor)
                }
                HStack(spacing: 8) {
                    if showPhase, let phaseLabel { Text(phaseLabel) }
                    if let errorLabel { Text(errorLabel).foregroundStyle(palette.negative) }
                }.font(.system(size: 11.5)).foregroundStyle(palette.textTertiary)
            }
            Spacer()
            if let ts = op.updatedAt ?? op.createdAt {
                Text(relativeTime(ts)).font(.system(size: 11.5)).monospacedDigit().foregroundStyle(palette.textTertiary)
            }
            if artifactExists, let path = op.artifactPath {
                Button { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)]) } label: {
                    Image(systemName: "folder").font(.system(size: 12))
                }.buttonStyle(.geminiGhost).help(lang.text(zh: "在访达中显示", en: "Reveal in Finder"))
            }
        }
        .padding(.vertical, 9)
    }

    private func toolBreakdownText(item: MCPToolBreakdown, active: Int) -> String {
        if active > 0 && item.failed > 0 { return lang.text(zh: "完成 \(item.completed) · 进行 \(active) · 失败 \(item.failed)", en: "\(item.completed) ok · \(active) active · \(item.failed) err") }
        if active > 0 { return lang.text(zh: "完成 \(item.completed) · 进行 \(active)", en: "\(item.completed) ok · \(active) active") }
        if item.failed > 0 { return lang.text(zh: "完成 \(item.completed) · 失败 \(item.failed)", en: "\(item.completed) ok · \(item.failed) err") }
        return lang.text(zh: "完成 \(item.completed)", en: "\(item.completed) ok")
    }

    private func localizedToolName(_ raw: String) -> String {
        switch raw.lowercased() {
        case "gemini_generate_image": lang.text(zh: "图像生成", en: "Image Generation")
        case "gemini_edit_image": lang.text(zh: "图像编辑", en: "Image Editing")
        case "gemini_generate_music": lang.text(zh: "音乐生成", en: "Music Generation")
        case "gemini_generate_video": lang.text(zh: "视频生成", en: "Video Generation")
        case "gemini_deep_research", "gemini_research", "research": lang.text(zh: "深度研究", en: "Deep Research")
        case "gemini_run_task": lang.text(zh: "任务执行", en: "Task Execution")
        case "gemini_notebook_chat": lang.text(zh: "笔记本对话", en: "Notebook Chat")
        case "gemini_ask": lang.text(zh: "智能问答", en: "Ask Gemini")
        case "gemini_check_quota": lang.text(zh: "配额查询", en: "Quota Check")
        default: raw
        }
    }

    private func localizedState(_ raw: String) -> String {
        switch raw.lowercased() {
        case "accepted": lang.text(zh: "已受理", en: "Accepted")
        case "completed", "succeeded", "done": lang.text(zh: "已完成", en: "Completed")
        case "running": lang.text(zh: "运行中", en: "Running")
        case "partial": lang.text(zh: "待回读", en: "Awaiting Readback")
        case "pending": lang.text(zh: "等待中", en: "Pending")
        case "queued": lang.text(zh: "排队中", en: "Queued")
        case "failed", "error": lang.text(zh: "失败", en: "Failed")
        case "cancelled", "canceled": lang.text(zh: "已取消", en: "Cancelled")
        default: raw
        }
    }

    private func localizedPhase(_ raw: String) -> String? {
        let t = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return nil }
        return switch t.lowercased() {
        case "generation_observed": lang.text(zh: "已检测到生成中", en: "Generation observed")
        case "created": lang.text(zh: "任务已创建", en: "Task created")
        case "pending": lang.text(zh: "等待执行", en: "Pending")
        case "media_readback_paused": lang.text(zh: "等待产物回读", en: "Paused for media readback")
        case "media_artifact_not_observed": lang.text(zh: "未检测到生成产物", en: "No media artifact observed")
        case "completed", "done": lang.text(zh: "已完成", en: "Completed")
        case "submitted": lang.text(zh: "已提交", en: "Submitted")
        case "polling": lang.text(zh: "轮询结果中", en: "Polling result")
        case "downloading": lang.text(zh: "下载产物中", en: "Downloading output")
        default: t
        }
    }

    private func localizedError(_ raw: String) -> String? {
        let t = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return nil }
        return switch t.lowercased() {
        case "media_artifact_not_observed": lang.text(zh: "未检测到生成产物", en: "No media artifact observed")
        case "media_readback_paused": lang.text(zh: "等待产物回读", en: "Paused for media readback")
        case "timeout": lang.text(zh: "等待超时", en: "Timed out")
        case "rate_limited": lang.text(zh: "触发限流", en: "Rate limited")
        case "auth_required": lang.text(zh: "需要重新登录", en: "Authentication required")
        default: t
        }
    }

    private func tone(forState raw: String) -> StatusTone {
        switch raw.lowercased() {
        case "completed", "succeeded", "done": .positive
        case "running", "partial", "queued", "pending", "accepted": .warning
        case "failed", "error", "cancelled", "canceled": .negative
        default: .neutral
        }
    }

    private func relativeTime(_ epochSeconds: Double) -> String {
        let e = max(0, Int(Date().timeIntervalSince1970 - epochSeconds))
        if e < 60 { return lang.text(zh: "\(e) 秒前", en: "\(e)s ago") }
        if e < 3600 { return lang.text(zh: "\(e / 60) 分钟前", en: "\(e / 60)m ago") }
        return lang.text(zh: "\(e / 3600) 小时前", en: "\(e / 3600)h ago")
    }
}
