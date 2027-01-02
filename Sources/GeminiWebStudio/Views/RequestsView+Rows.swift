import AppKit
import GeminiWebCoreKit
import SwiftUI

extension RequestsView {
    func structuredRequestsList(palette: GeminiPalette) -> some View {
        let sourceRows = isPaused ? frozenRequests : store.recentRequests
        let filtered = sourceRows.filter { row in
            if modelFilter != "all" {
                let rowModel = row.model.lowercased()
                let matchesCanonical = rowModel == modelFilter || rowModel.hasSuffix("-\(modelFilter)")
                let matchesLegacyHydrogen = modelFilter == "helium" && (rowModel == "hydrogen" || rowModel.hasSuffix("-hydrogen"))
                if !matchesCanonical && !matchesLegacyHydrogen {
                    return false
                }
            }
            if statusFilter != "all" {
                let isOK = row.status.lowercased() == "ok"
                if statusFilter == "ok" && !isOK { return false }
                if statusFilter == "error" && isOK { return false }
            }
            if !searchText.isEmpty {
                let q = searchText.lowercased()
                let hay = "\(row.id) \(row.endpoint) \(row.model) \(row.transport) \(row.errorType ?? "") \(row.errorCode ?? "")".lowercased()
                if !hay.contains(q) { return false }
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
                            if idx > 0 {
                                Divider().overlay(palette.dividerSubtle)
                            }
                            requestRow(req, palette: palette)
                        }
                    }
                    .padding(.vertical, 8)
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
                Button(lang.text(zh: "重试连接", en: "Retry Connection")) {
                    Task { await store.refreshAll() }
                }
                .buttonStyle(.geminiPrimary)
            }
        } else if store.lastErrorRequiresSettings {
            ContentUnavailableView {
                Label(lang.text(zh: "需要 API 密钥 (401)", en: "API Key Required (401)"), systemImage: "key.slash")
            } description: {
                Text(lang.text(zh: "网关已启用鉴权，请在设置中配置正确的 API 密钥。", en: "Gateway authentication failed. Configure API Key in Settings."))
            } actions: {
                Button(lang.text(zh: "重试", en: "Retry")) {
                    Task { await store.refreshFastTelemetry() }
                }
                .buttonStyle(.geminiTonal)
            }
        } else if let reqErr = store.requestsError, !reqErr.isEmpty {
            ContentUnavailableView {
                Label(lang.text(zh: "加载请求记录失败", en: "Failed to Load Requests"), systemImage: "exclamationmark.triangle")
            } description: {
                Text(reqErr)
            } actions: {
                HStack(spacing: 8) {
                    Button(lang.text(zh: "立即刷新", en: "Refresh Now")) {
                        Task { await store.refreshFastTelemetry() }
                    }
                    .buttonStyle(.geminiPrimary)
                    if let openServiceLogs {
                        Button(lang.text(zh: "查看运行日志", en: "Service Logs")) {
                            openServiceLogs()
                        }
                        .buttonStyle(.geminiTonal)
                    }
                }
            }
        } else {
            ContentUnavailableView(
                lang.text(zh: "没有匹配的请求", en: "No Matching Requests"),
                systemImage: "tray",
                description: Text(
                    lang.text(
                        zh: "最近的网关请求会实时显示在此处（仅元数据，不包含任何提示词内容）。",
                        en: "Recent gateway requests appear here in real time (metadata only, zero prompt content)."
                    )
                )
            )
        }
    }

    private func requestRow(_ req: GatewayRequestRecord, palette: GeminiPalette) -> some View {
        let isExpanded = expandedRequestID == req.id
        let inTokens = Formatters.tokens(req.inputTokensEst)
        let outTokens = Formatters.tokens(req.outputTokensEst)

        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                Circle()
                    .fill(req.status == "ok" ? palette.positive : palette.negative)
                    .frame(width: 6, height: 6)

                Text(Formatters.clockTime(req.timestamp))
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundStyle(palette.textTertiary)
                    .frame(width: 64, alignment: .leading)

                Text(req.model)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(palette.textSecondary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(palette.surfaceElevated, in: RoundedRectangle(cornerRadius: 6, style: .continuous))

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 8) {
                        Text(req.endpoint)
                            .font(.system(size: 13.5, weight: .medium))
                            .foregroundStyle(palette.textPrimary)
                        if req.stickyHit {
                            Text(lang.text(zh: "会话命中", en: "Sticky Hit"))
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(palette.positive)
                        }
                        if req.toolCallsCount > 0 {
                            Text(lang.text(zh: "\(req.toolCallsCount) 次工具调用", en: "\(req.toolCallsCount) tools"))
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(palette.blue)
                        }
                        if let retries = req.retryCount, retries > 0 {
                            let reasonSuffix = req.retryReason.flatMap { raw -> String? in
                                let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
                                return trimmed.isEmpty ? nil : " (\(localizedRetryReason(trimmed)))"
                            } ?? ""
                            Text(lang.text(zh: "自愈重试 \(retries) 次\(reasonSuffix)", en: "Retried \(retries)x\(reasonSuffix)"))
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(palette.warning)
                        }
                    }
                    Text(
                        lang.text(
                            zh: "\(req.transport) · 思考 \(req.thinkingLevel) · 输入 \(inTokens) / 输出 \(outTokens)",
                            en: "\(req.transport) · thinking \(req.thinkingLevel) · in \(inTokens) / out \(outTokens)"
                        ) + (req.errorType.map { " · \($0)" } ?? "")
                    )
                    .font(.system(size: 11.5))
                    .foregroundStyle(palette.textTertiary)
                }

                Spacer()

                VStack(alignment: .trailing, spacing: 2) {
                    Text(Formatters.duration(ms: req.elapsedMs))
                        .font(.system(size: 13.5, weight: .medium))
                        .foregroundStyle(palette.textPrimary)
                        .monospacedDigit()
                    HStack(spacing: 6) {
                        if let ttft = req.ttftMs, ttft > 0 {
                            Text("TTFT \(Formatters.duration(ms: ttft))")
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(palette.blue)
                                .monospacedDigit()
                        }
                        if req.waitMs > 0 {
                            Text(lang.text(zh: "等待 \(Formatters.duration(ms: req.waitMs))", en: "wait \(Formatters.duration(ms: req.waitMs))"))
                                .font(.system(size: 11))
                                .foregroundStyle(palette.textTertiary)
                                .monospacedDigit()
                        }
                    }
                }

                Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(palette.textTertiary)
            }
            .contentShape(Rectangle())
            .onTapGesture {
                withAnimation(StudioMotion.spring(reduceMotion: reduceMotion, response: 0.25, dampingFraction: 0.86)) {
                    expandedRequestID = isExpanded ? nil : req.id
                }
            }

            if isExpanded {
                expandedDetailRow(req, palette: palette)
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
    }

    private func expandedDetailRow(_ req: GatewayRequestRecord, palette: GeminiPalette) -> some View {
        HStack(spacing: 14) {
            detailField(lang.text(zh: "请求 ID", en: "Request ID"), req.id, palette: palette)
            detailField(lang.text(zh: "传输方式", en: "Transport"), req.transport, palette: palette)
            detailField(lang.text(zh: "思考深度", en: "Thinking"), req.thinkingLevel, palette: palette)
            if let ttft = req.ttftMs, ttft > 0 {
                detailField("TTFT", Formatters.duration(ms: ttft), palette: palette)
            }
            detailField(
                lang.text(zh: "Token 用量", en: "Tokens"),
                req.cachedTokensEst > 0
                    ? lang.text(
                        zh: "输入 \(req.inputTokensEst) / 输出 \(req.outputTokensEst) / 缓存 \(req.cachedTokensEst)",
                        en: "in \(req.inputTokensEst) / out \(req.outputTokensEst) / cached \(req.cachedTokensEst)"
                    )
                    : lang.text(
                        zh: "输入 \(req.inputTokensEst) / 输出 \(req.outputTokensEst)",
                        en: "in \(req.inputTokensEst) / out \(req.outputTokensEst)"
                    ),
                palette: palette
            )
            if let retries = req.retryCount, retries > 0 {
                let retryVal = req.retryReason.flatMap { raw -> String? in
                    let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
                    return trimmed.isEmpty ? nil : "\(localizedRetryReason(trimmed)) (\(retries)x)"
                } ?? "\(retries)x"
                detailField(lang.text(zh: "重试恢复", en: "Retries"), retryVal, palette: palette)
            }
            if let errCode = req.errorCode, !errCode.isEmpty {
                detailField(lang.text(zh: "错误码", en: "Code"), errCode, palette: palette)
            }
            if let errType = req.errorType, !errType.isEmpty {
                detailField(lang.text(zh: "错误类型", en: "Error"), errType, palette: palette)
            }
            Spacer()
            if req.status.lowercased() != "ok", let openServiceLogs {
                Button {
                    openServiceLogs()
                } label: {
                    Label(
                        lang.text(zh: "查看日志", en: "Service Logs"),
                        systemImage: "terminal"
                    )
                }
                .buttonStyle(.geminiTonalCompact)
            }
            Button {
                copyRequestSummary(req)
            } label: {
                Label(
                    copiedRequestID == req.id
                        ? lang.text(zh: "已复制", en: "Copied")
                        : lang.text(zh: "复制", en: "Copy"),
                    systemImage: copiedRequestID == req.id ? "checkmark" : "doc.on.doc"
                )
            }
            .buttonStyle(.geminiTonalCompact)
        }
        .padding(.top, 4)
    }

    private func copyRequestSummary(_ req: GatewayRequestRecord) {
        var parts = [
            Formatters.clockTime(req.timestamp),
            "[\(req.status)]",
            req.model,
            req.endpoint,
            "id=\(req.id)",
            "transport=\(req.transport)",
            "elapsed=\(req.elapsedMs)ms",
            "wait=\(req.waitMs)ms",
            "sticky=\(req.stickyHit)",
        ]
        if let retries = req.retryCount, retries > 0 {
            parts.append("retries=\(retries)")
        }
        if let retryReason = req.retryReason, !retryReason.isEmpty {
            parts.append("retry_reason=\(retryReason)")
        }
        if let errCode = req.errorCode, !errCode.isEmpty {
            parts.append("error_code=\(errCode)")
        }
        if let errType = req.errorType, !errType.isEmpty {
            parts.append("error_type=\(errType)")
        }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(parts.joined(separator: " "), forType: .string)
        copiedRequestID = req.id
        copyResetTask?.cancel()
        copyResetTask = Task {
            try? await Task.sleep(for: .seconds(1.5))
            guard !Task.isCancelled else { return }
            if copiedRequestID == req.id { copiedRequestID = nil }
        }
    }

    private func localizedRetryReason(_ raw: String) -> String {
        switch raw.lowercased() {
        case "canned_refusal": return lang.text(zh: "模板拒答", en: "Canned Refusal")
        case "tool_amnesia": return lang.text(zh: "工具遗忘", en: "Tool Amnesia")
        case "completed_failure": return lang.text(zh: "生成异常", en: "Generation Error")
        case "malformed_tool_call_batch": return lang.text(zh: "工具调用格式异常", en: "Malformed Tool Call")
        case "continuation_rejected": return lang.text(zh: "会话续传被拒", en: "Continuation Rejected")
        case "auth_refresh": return lang.text(zh: "凭据刷新", en: "Auth Refresh")
        case "empty_response": return lang.text(zh: "空响应", en: "Empty Response")
        case "truncated_response": return lang.text(zh: "响应截断", en: "Truncated Response")
        default: return raw
        }
    }

    private func detailField(_ label: String, _ value: String, palette: GeminiPalette) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(.system(size: 10.5))
                .foregroundStyle(palette.textTertiary)
            Text(value)
                .font(.system(size: 11.5, design: .monospaced))
                .foregroundStyle(palette.textSecondary)
                .textSelection(.enabled)
        }
    }
}
