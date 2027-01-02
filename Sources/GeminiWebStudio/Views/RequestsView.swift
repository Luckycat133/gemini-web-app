import AppKit
import GeminiWebCoreKit
import SwiftUI

struct RequestsView: View {
    @Bindable var store: AppStore
    var openServiceLogs: (() -> Void)? = nil
    @State private var searchText = ""
    @State private var modelFilter = "all"
    @State private var statusFilter = "all"
    @State private var isPaused = false
    @State private var frozenRequests: [GatewayRequestRecord] = []
    @State private var expandedRequestID: String?
    @State private var copiedRequestID: String?
    @State private var copyResetTask: Task<Void, Never>? = nil
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.studioLang) private var lang
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var sourceRows: [GatewayRequestRecord] { isPaused ? frozenRequests : store.recentRequests }

    var body: some View {
        let palette = GeminiPalette(scheme: colorScheme)
        VStack(alignment: .leading, spacing: 14) {
            filterBar(palette: palette)
            structuredRequestsList(palette: palette)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(palette.surface).shadow(color: palette.cardShadowColor, radius: 10, x: 0, y: 3))
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(palette.cardBorderGradient, lineWidth: 0.75))
                .padding(.horizontal, 28).padding(.bottom, 28)
        }
        .onDisappear {
            copyResetTask?.cancel()
            copyResetTask = nil
        }
    }

    @ViewBuilder
    private var streamControlButtons: some View {
        let errorCount = sourceRows.filter { $0.status.lowercased() != "ok" }.count
        if errorCount > 0 {
            Button { statusFilter = (statusFilter == "error") ? "all" : "error" } label: {
                Label(lang.text(zh: "\(errorCount) 条错误", en: "\(errorCount) errors"), systemImage: "exclamationmark.triangle.fill")
            }
            .buttonStyle(statusFilter == "error" ? .geminiPrimaryCompact : .geminiTonalCompact)
            .help(statusFilter == "error" ? lang.text(zh: "显示全部状态请求", en: "Show all request statuses") : lang.text(zh: "仅筛选失败或拒绝的请求", en: "Filter to failed or refused requests"))
        }
        Button {
            if isPaused {
                isPaused = false
            } else {
                frozenRequests = store.recentRequests
                isPaused = true
            }
        } label: {
            Label(isPaused ? lang.text(zh: "恢复实时", en: "Resume Live") : lang.text(zh: "暂停", en: "Pause"), systemImage: isPaused ? "play.fill" : "pause.fill")
        }
        .buttonStyle(isPaused ? .geminiPrimaryCompact : .geminiTonalCompact)
        .help(isPaused ? lang.text(zh: "恢复实时请求流更新", en: "Resume live request tail") : lang.text(zh: "暂停实时更新以便检视当前条目", en: "Pause live updates to inspect entries"))
    }

    private func filterBar(palette: GeminiPalette) -> some View {
        HStack(spacing: 10) {
            StudioSearchField(placeholder: lang.text(zh: "搜索端点、模型或错误码…", en: "Search endpoint, model, or error…"), text: $searchText)
            StudioFilterPopover(
                options: ["all", "auto", "helium", "neon", "carbon"],
                selection: $modelFilter,
                label: { $0 == "all" ? lang.text(zh: "全部模型", en: "All Models") : $0 },
                minWidth: 160
            )
            StudioFilterPopover(
                options: ["all", "ok", "error"],
                selection: $statusFilter,
                label: statusLabel,
                minWidth: 140
            )
            streamControlButtons
        }
        .padding(.horizontal, 12).padding(.vertical, 9)
        .frame(maxWidth: .infinity, alignment: .leading)
        .studioSurface(palette, cornerRadius: 10, elevated: false)
        .padding(.horizontal, 28)
    }

    private func statusLabel(_ s: String) -> String {
        switch s {
        case "ok": lang.text(zh: "成功", en: "OK")
        case "error": lang.text(zh: "错误", en: "Error")
        default: lang.text(zh: "全部状态", en: "All Status")
        }
    }

    private func structuredRequestsList(palette: GeminiPalette) -> some View {
        let filtered = sourceRows.filter { row in
            if modelFilter != "all" {
                let m = row.model.lowercased()
                let ok = m == modelFilter || m.hasSuffix("-\(modelFilter)") || (modelFilter == "helium" && (m == "hydrogen" || m.hasSuffix("-hydrogen")))
                if !ok { return false }
            }
            if statusFilter != "all" {
                let isOK = row.status.lowercased() == "ok"
                if (statusFilter == "ok" && !isOK) || (statusFilter == "error" && isOK) { return false }
            }
            if !searchText.isEmpty {
                let q = searchText.lowercased()
                if !"\(row.id) \(row.endpoint) \(row.model) \(row.transport) \(row.errorType ?? "") \(row.errorCode ?? "")".lowercased().contains(q) { return false }
            }
            return true
        }
        return Group {
            if filtered.isEmpty {
                emptyRequestsState()
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(Array(filtered.enumerated()), id: \.element.id) { idx, req in
                            if idx > 0 { Divider().overlay(palette.dividerSubtle) }
                            requestRow(req, palette: palette)
                        }
                    }.padding(.vertical, 8)
                }
            }
        }
    }

    @ViewBuilder
    private func emptyRequestsState() -> some View {
        if !store.isGatewayOnline {
            ContentUnavailableView {
                Label(lang.text(zh: "网关已离线", en: "Gateway Offline"), systemImage: "wifi.slash")
            } description: {
                Text(lang.text(zh: "无法连接本地网关，请确认服务已启动或检查连接设置。", en: "Unable to reach gateway. Check service status or connection settings."))
            } actions: {
                Button(lang.text(zh: "重试连接", en: "Retry Connection")) { Task { await store.refreshAll() } }.buttonStyle(.geminiPrimary)
            }
        } else if store.lastErrorRequiresSettings {
            ContentUnavailableView {
                Label(lang.text(zh: "需要 API 密钥 (401)", en: "API Key Required (401)"), systemImage: "key.slash")
            } description: {
                Text(lang.text(zh: "网关已启用鉴权，请在设置中配置正确的 API 密钥。", en: "Gateway authentication failed. Configure API Key in Settings."))
            } actions: {
                Button(lang.text(zh: "重试", en: "Retry")) { Task { await store.refreshFastTelemetry() } }.buttonStyle(.geminiTonal)
            }
        } else if let reqErr = store.requestsError, !reqErr.isEmpty {
            ContentUnavailableView {
                Label(lang.text(zh: "加载请求记录失败", en: "Failed to Load Requests"), systemImage: "exclamationmark.triangle")
            } description: { Text(reqErr) } actions: {
                HStack(spacing: 8) {
                    Button(lang.text(zh: "立即刷新", en: "Refresh Now")) { Task { await store.refreshFastTelemetry() } }.buttonStyle(.geminiPrimary)
                    if let openServiceLogs { Button(lang.text(zh: "查看运行日志", en: "Service Logs"), action: openServiceLogs).buttonStyle(.geminiTonal) }
                }
            }
        } else {
            ContentUnavailableView(
                lang.text(zh: "没有匹配的请求", en: "No Matching Requests"), systemImage: "tray",
                description: Text(lang.text(zh: "最近的网关请求会实时显示在此处（仅元数据，不包含任何提示词内容）。", en: "Recent gateway requests appear here in real time (metadata only, zero prompt content)."))
            )
        }
    }

    private func requestRow(_ req: GatewayRequestRecord, palette: GeminiPalette) -> some View {
        let isExpanded = expandedRequestID == req.id
        let inTok = Formatters.tokens(req.inputTokensEst), outTok = Formatters.tokens(req.outputTokensEst)
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                Circle().fill(req.status == "ok" ? palette.positive : palette.negative).frame(width: 6, height: 6)
                Text(Formatters.clockTime(req.timestamp)).font(.system(size: 12, design: .monospaced)).foregroundStyle(palette.textTertiary).frame(width: 64, alignment: .leading)
                Text(req.model).font(.system(size: 11.5, weight: .medium)).foregroundStyle(palette.textSecondary)
                    .padding(.horizontal, 8).padding(.vertical, 3).background(palette.surfaceElevated, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 8) {
                        Text(req.endpoint).font(.system(size: 13.5, weight: .medium)).foregroundStyle(palette.textPrimary)
                        if req.stickyHit { Text(lang.text(zh: "会话命中", en: "Sticky Hit")).font(.system(size: 11, weight: .medium)).foregroundStyle(palette.positive) }
                        if req.toolCallsCount > 0 { Text(lang.text(zh: "\(req.toolCallsCount) 次工具调用", en: "\(req.toolCallsCount) tools")).font(.system(size: 11, weight: .medium)).foregroundStyle(palette.blue) }
                        if let retries = req.retryCount, retries > 0 {
                            let suffix = req.retryReason.flatMap { let t = $0.trimmingCharacters(in: .whitespacesAndNewlines); return t.isEmpty ? nil : " (\(localizedRetryReason(t)))" } ?? ""
                            Text(lang.text(zh: "自愈重试 \(retries) 次\(suffix)", en: "Retried \(retries)x\(suffix)")).font(.system(size: 11, weight: .medium)).foregroundStyle(palette.warning)
                        }
                    }
                    Text(lang.text(zh: "\(req.transport) · 思考 \(req.thinkingLevel) · 输入 \(inTok) / 输出 \(outTok)", en: "\(req.transport) · thinking \(req.thinkingLevel) · in \(inTok) / out \(outTok)") + (req.errorType.map { " · \($0)" } ?? ""))
                        .font(.system(size: 11.5)).foregroundStyle(palette.textTertiary)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 2) {
                    Text(Formatters.duration(ms: req.elapsedMs)).font(.system(size: 13.5, weight: .medium)).foregroundStyle(palette.textPrimary).monospacedDigit()
                    HStack(spacing: 6) {
                        if let ttft = req.ttftMs, ttft > 0 { Text("TTFT \(Formatters.duration(ms: ttft))").font(.system(size: 11, weight: .medium)).foregroundStyle(palette.blue).monospacedDigit() }
                        if req.waitMs > 0 { Text(lang.text(zh: "等待 \(Formatters.duration(ms: req.waitMs))", en: "wait \(Formatters.duration(ms: req.waitMs))")).font(.system(size: 11)).foregroundStyle(palette.textTertiary).monospacedDigit() }
                    }
                }
                Image(systemName: isExpanded ? "chevron.up" : "chevron.down").font(.system(size: 10.5, weight: .medium)).foregroundStyle(palette.textTertiary)
            }
            .contentShape(Rectangle())
            .onTapGesture {
                withAnimation(StudioMotion.spring(reduceMotion: reduceMotion, response: 0.25, dampingFraction: 0.86)) {
                    expandedRequestID = isExpanded ? nil : req.id
                }
            }
            if isExpanded { expandedDetailRow(req, palette: palette) }
        }
        .padding(.horizontal, 18).padding(.vertical, 12)
    }

    private func expandedDetailRow(_ req: GatewayRequestRecord, palette: GeminiPalette) -> some View {
        let tokText = req.cachedTokensEst > 0
            ? lang.text(zh: "输入 \(req.inputTokensEst) / 输出 \(req.outputTokensEst) / 缓存 \(req.cachedTokensEst)", en: "in \(req.inputTokensEst) / out \(req.outputTokensEst) / cached \(req.cachedTokensEst)")
            : lang.text(zh: "输入 \(req.inputTokensEst) / 输出 \(req.outputTokensEst)", en: "in \(req.inputTokensEst) / out \(req.outputTokensEst)")
        return HStack(spacing: 14) {
            detailField(lang.text(zh: "请求 ID", en: "Request ID"), req.id, palette: palette)
            detailField(lang.text(zh: "传输方式", en: "Transport"), req.transport, palette: palette)
            detailField(lang.text(zh: "思考深度", en: "Thinking"), req.thinkingLevel, palette: palette)
            if let ttft = req.ttftMs, ttft > 0 { detailField("TTFT", Formatters.duration(ms: ttft), palette: palette) }
            detailField(lang.text(zh: "Token 用量", en: "Tokens"), tokText, palette: palette)
            if let retries = req.retryCount, retries > 0 {
                let val = req.retryReason.flatMap { let t = $0.trimmingCharacters(in: .whitespacesAndNewlines); return t.isEmpty ? nil : "\(localizedRetryReason(t)) (\(retries)x)" } ?? "\(retries)x"
                detailField(lang.text(zh: "重试恢复", en: "Retries"), val, palette: palette)
            }
            if let errCode = req.errorCode, !errCode.isEmpty { detailField(lang.text(zh: "错误码", en: "Code"), errCode, palette: palette) }
            if let errType = req.errorType, !errType.isEmpty { detailField(lang.text(zh: "错误类型", en: "Error"), errType, palette: palette) }
            Spacer()
            if req.status.lowercased() != "ok", let openServiceLogs {
                Button { openServiceLogs() } label: { Label(lang.text(zh: "查看日志", en: "Service Logs"), systemImage: "terminal") }.buttonStyle(.geminiTonalCompact)
            }
            Button { copyRequestSummary(req) } label: {
                Label(copiedRequestID == req.id ? lang.text(zh: "已复制", en: "Copied") : lang.text(zh: "复制", en: "Copy"), systemImage: copiedRequestID == req.id ? "checkmark" : "doc.on.doc")
            }.buttonStyle(.geminiTonalCompact)
        }
        .padding(.top, 4)
    }

    private func copyRequestSummary(_ req: GatewayRequestRecord) {
        var parts = [Formatters.clockTime(req.timestamp), "[\(req.status)]", req.model, req.endpoint, "id=\(req.id)", "transport=\(req.transport)", "elapsed=\(req.elapsedMs)ms", "wait=\(req.waitMs)ms", "sticky=\(req.stickyHit)"]
        if let r = req.retryCount, r > 0 { parts.append("retries=\(r)") }
        if let rr = req.retryReason, !rr.isEmpty { parts.append("retry_reason=\(rr)") }
        if let ec = req.errorCode, !ec.isEmpty { parts.append("error_code=\(ec)") }
        if let et = req.errorType, !et.isEmpty { parts.append("error_type=\(et)") }
        NSPasteboard.copyString(parts.joined(separator: " "))
        copiedRequestID = req.id
        copyResetTask?.cancel()
        copyResetTask = Task {
            try? await Task.sleep(for: .seconds(1.5))
            if !Task.isCancelled, copiedRequestID == req.id { copiedRequestID = nil }
        }
    }

    private func localizedRetryReason(_ raw: String) -> String {
        switch raw.lowercased() {
        case "canned_refusal": lang.text(zh: "模板拒答", en: "Canned Refusal")
        case "tool_amnesia": lang.text(zh: "工具遗忘", en: "Tool Amnesia")
        case "completed_failure": lang.text(zh: "生成异常", en: "Generation Error")
        case "malformed_tool_call_batch": lang.text(zh: "工具调用格式异常", en: "Malformed Tool Call")
        case "continuation_rejected": lang.text(zh: "会话续传被拒", en: "Continuation Rejected")
        case "auth_refresh": lang.text(zh: "凭据刷新", en: "Auth Refresh")
        case "empty_response": lang.text(zh: "空响应", en: "Empty Response")
        case "truncated_response": lang.text(zh: "响应截断", en: "Truncated Response")
        default: raw
        }
    }

    private func detailField(_ label: String, _ value: String, palette: GeminiPalette) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(.system(size: 10.5)).foregroundStyle(palette.textTertiary)
            Text(value).font(.system(size: 11.5, design: .monospaced)).foregroundStyle(palette.textSecondary).textSelection(.enabled)
        }
    }
}
