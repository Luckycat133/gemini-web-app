import AppKit
import GeminiWebCoreKit
import SwiftUI

extension MCPMonitorView {
    func recentOperationsSection(operations: [MCPOperationItem], palette: GeminiPalette) -> some View {
        let filtered = operations.filter { op in
            let state = op.state.lowercased()
            switch operationFilter {
            case .all: return true
            case .active: return state == "running" || state == "partial" || state == "queued" || state == "pending" || state == "accepted"
            case .issues: return state == "failed" || state == "error" || state == "cancelled" || state == "canceled"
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
        let artifactExists = isLocalSource && (op.artifactPath.map { FileManager.default.fileExists(atPath: $0) } ?? false)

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

    func localizedToolName(_ raw: String) -> String {
        switch raw.lowercased() {
        case "gemini_generate_image": return lang.text(zh: "图像生成", en: "Image Generation")
        case "gemini_edit_image": return lang.text(zh: "图像编辑", en: "Image Editing")
        case "gemini_generate_music": return lang.text(zh: "音乐生成", en: "Music Generation")
        case "gemini_generate_video": return lang.text(zh: "视频生成", en: "Video Generation")
        case "gemini_deep_research", "gemini_research", "research": return lang.text(zh: "深度研究", en: "Deep Research")
        case "gemini_run_task": return lang.text(zh: "任务执行", en: "Task Execution")
        case "gemini_notebook_chat": return lang.text(zh: "笔记本对话", en: "Notebook Chat")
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
        case "pending": return lang.text(zh: "等待中", en: "Pending")
        case "queued": return lang.text(zh: "排队中", en: "Queued")
        case "failed", "error": return lang.text(zh: "失败", en: "Failed")
        case "cancelled", "canceled": return lang.text(zh: "已取消", en: "Cancelled")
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
        case "running", "partial", "queued", "pending", "accepted": return .warning
        case "failed", "error", "cancelled", "canceled": return .negative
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
