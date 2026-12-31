import AppKit
import GeminiWebCoreKit
import SwiftUI

struct RequestsView: View {
    @Bindable var store: AppStore
    var embedded: Bool = false
    var openServiceLogs: (() -> Void)? = nil
    @State private var searchText: String = ""
    @State private var modelFilter: String = "all"
    @State private var statusFilter: String = "all"
    @State private var showModelPopover: Bool = false
    @State private var showStatusPopover: Bool = false
    @State private var isPaused: Bool = false
    @State private var frozenRequests: [GatewayRequestRecord] = []
    @State private var expandedRequestID: String?
    @State private var copiedRequestID: String?
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.studioLang) private var lang

    var body: some View {
        let palette = GeminiPalette(scheme: colorScheme)
        VStack(alignment: .leading, spacing: 14) {
            if !embedded {
                GeminiPageHeader(
                    title: lang.text(zh: "请求记录", en: "Requests"),
                    subtitle: lang.text(
                        zh: "实时网关请求遥测与延迟明细（仅元数据，不含任何提示词或 Cookie 内容）。",
                        en: "Real-time gateway request telemetry and latency details (metadata only, zero prompt or cookie content)."
                    ),
                    trailing: {
                    let sourceRows = isPaused ? frozenRequests : store.recentRequests
                    let errorCount = sourceRows.filter { $0.status.lowercased() != "ok" }.count
                    HStack(spacing: 8) {
                        if errorCount > 0 {
                            Button {
                                statusFilter = (statusFilter == "error") ? "all" : "error"
                            } label: {
                                Label(
                                    lang.text(zh: "\(errorCount) 条错误", en: "\(errorCount) errors"),
                                    systemImage: "exclamationmark.triangle.fill"
                                )
                            }
                            .buttonStyle(statusFilter == "error" ? .geminiPrimaryCompact : .geminiTonalCompact)
                            .help(
                                statusFilter == "error"
                                    ? lang.text(zh: "显示全部状态请求", en: "Show all request statuses")
                                    : lang.text(zh: "仅筛选失败或拒绝的请求", en: "Filter to failed or refused requests")
                            )
                        }

                        Button {
                            if isPaused {
                                isPaused = false
                            } else {
                                frozenRequests = store.recentRequests
                                isPaused = true
                            }
                        } label: {
                            Label(
                                isPaused
                                    ? lang.text(zh: "恢复实时", en: "Resume Live")
                                    : lang.text(zh: "暂停", en: "Pause"),
                                systemImage: isPaused ? "play.fill" : "pause.fill"
                            )
                        }
                        .buttonStyle(isPaused ? .geminiPrimaryCompact : .geminiTonalCompact)
                        .help(
                            isPaused
                                ? lang.text(zh: "恢复实时请求流更新", en: "Resume live request tail")
                                : lang.text(zh: "暂停实时更新以便检视当前条目", en: "Pause live updates to inspect entries")
                        )
                    }
                }
            )
            .padding(.horizontal, 28)
            .padding(.top, 8)
            }

            let sourceRows = isPaused ? frozenRequests : store.recentRequests
            let errorCount = sourceRows.filter { $0.status.lowercased() != "ok" }.count

            HStack(spacing: 10) {
                StudioSearchField(
                    placeholder: lang.text(zh: "搜索端点、模型或错误码…", en: "Search endpoint, model, or error…"),
                    text: $searchText
                )

                geminiPopoverPill(
                    label: modelFilter == "all" ? lang.text(zh: "全部模型", en: "All Models") : modelFilter,
                    isPresented: $showModelPopover,
                    palette: palette
                ) {
                    VStack(alignment: .leading, spacing: 2) {
                        ForEach(["all", "auto", "helium", "neon", "carbon"], id: \.self) { m in
                            popoverRow(
                                title: m == "all" ? lang.text(zh: "全部模型", en: "All Models") : m,
                                isSelected: modelFilter == m,
                                palette: palette
                            ) {
                                modelFilter = m
                                showModelPopover = false
                            }
                        }
                    }
                    .padding(6)
                    .frame(minWidth: 160)
                }

                geminiPopoverPill(
                    label: statusFilterLabel(statusFilter),
                    isPresented: $showStatusPopover,
                    palette: palette
                ) {
                    VStack(alignment: .leading, spacing: 2) {
                        popoverRow(
                            title: lang.text(zh: "全部状态", en: "All Status"),
                            isSelected: statusFilter == "all",
                            palette: palette
                        ) {
                            statusFilter = "all"
                            showStatusPopover = false
                        }
                        popoverRow(
                            title: lang.text(zh: "成功", en: "OK"),
                            isSelected: statusFilter == "ok",
                            palette: palette
                        ) {
                            statusFilter = "ok"
                            showStatusPopover = false
                        }
                        popoverRow(
                            title: lang.text(zh: "错误", en: "Error"),
                            isSelected: statusFilter == "error",
                            palette: palette
                        ) {
                            statusFilter = "error"
                            showStatusPopover = false
                        }
                    }
                    .padding(6)
                    .frame(minWidth: 140)
                }

                if embedded {
                    if errorCount > 0 {
                        Button {
                            statusFilter = (statusFilter == "error") ? "all" : "error"
                        } label: {
                            Label(
                                lang.text(zh: "\(errorCount) 条错误", en: "\(errorCount) errors"),
                                systemImage: "exclamationmark.triangle.fill"
                            )
                        }
                        .buttonStyle(statusFilter == "error" ? .geminiPrimaryCompact : .geminiTonalCompact)
                    }

                    Button {
                        if isPaused {
                            isPaused = false
                        } else {
                            frozenRequests = store.recentRequests
                            isPaused = true
                        }
                    } label: {
                        Label(
                            isPaused
                                ? lang.text(zh: "恢复实时", en: "Resume Live")
                                : lang.text(zh: "暂停", en: "Pause"),
                            systemImage: isPaused ? "play.fill" : "pause.fill"
                        )
                    }
                    .buttonStyle(isPaused ? .geminiPrimaryCompact : .geminiTonalCompact)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(palette.surface)
                    .shadow(color: palette.cardShadowColor, radius: 8, x: 0, y: 2)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(palette.cardBorderGradient, lineWidth: 0.75)
            )
            .padding(.horizontal, 28)

            structuredRequestsList(palette: palette)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(palette.surface)
                        .shadow(color: palette.cardShadowColor, radius: 10, x: 0, y: 3)
                )
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(palette.cardBorderGradient, lineWidth: 0.75)
                )
                .padding(.horizontal, 28)
                .padding(.bottom, 28)
        }
    }

    private func geminiPopoverPill<Content: View>(
        label: String,
        isPresented: Binding<Bool>,
        palette: GeminiPalette,
        @ViewBuilder content: @escaping () -> Content
    ) -> some View {
        Button {
            isPresented.wrappedValue.toggle()
        } label: {
            HStack(spacing: 5) {
                Text(label)
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(palette.textSecondary)
                    .lineLimit(1)
                Image(systemName: "chevron.down")
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(palette.textTertiary)
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 6)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(palette.surfaceChip)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .strokeBorder(palette.glassStroke, lineWidth: 0.5)
            )
        }
        .buttonStyle(.plain)
        .fixedSize()
        .popover(isPresented: isPresented, arrowEdge: .bottom) {
            content()
        }
    }

    private func popoverRow(
        title: String,
        isSelected: Bool,
        palette: GeminiPalette,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Text(title)
                    .font(.system(size: 12.5, weight: isSelected ? .semibold : .regular))
                    .foregroundStyle(palette.textPrimary)
                Spacer(minLength: 12)
                if isSelected {
                    Image(systemName: "checkmark")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(palette.blue)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(isSelected ? palette.blue.opacity(0.12) : Color.clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func structuredRequestsList(palette: GeminiPalette) -> some View {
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
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(Array(filtered.enumerated()), id: \.element.id) { idx, req in
                            if idx > 0 {
                                Divider().overlay(palette.dividerSubtle)
                            }
                            let isExpanded = expandedRequestID == req.id
                            let inTokens = Formatters.tokens(req.inputTokensEst)
                            let outTokens = Formatters.tokens(req.outputTokensEst)
                            VStack(alignment: .leading, spacing: 10) {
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
                                                let reasonSuffix = req.retryReason.map { $0.isEmpty ? "" : " (\($0))" } ?? ""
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
                                    withAnimation(.spring(response: 0.25, dampingFraction: 0.86)) {
                                        expandedRequestID = isExpanded ? nil : req.id
                                    }
                                }

                                if isExpanded {
                                    HStack(spacing: 14) {
                                        detailField(lang.text(zh: "请求 ID", en: "Request ID"), req.id, palette: palette)
                                        detailField(lang.text(zh: "传输方式", en: "Transport"), req.transport, palette: palette)
                                        detailField(lang.text(zh: "思考深度", en: "Thinking"), req.thinkingLevel, palette: palette)
                                        if let ttft = req.ttftMs, ttft > 0 {
                                            detailField("TTFT", Formatters.duration(ms: ttft), palette: palette)
                                        }
                                        detailField(
                                            lang.text(zh: "Token 用量", en: "Tokens"),
                                            lang.text(
                                                zh: "输入 \(req.inputTokensEst) / 输出 \(req.outputTokensEst)"
                                                    + (req.cachedTokensEst > 0 ? " / 缓存 \(req.cachedTokensEst)" : ""),
                                                en: "in \(req.inputTokensEst) / out \(req.outputTokensEst)"
                                                    + (req.cachedTokensEst > 0 ? " / cached \(req.cachedTokensEst)" : "")
                                            ),
                                            palette: palette
                                        )
                                        if let retries = req.retryCount, retries > 0 {
                                            let retryVal = req.retryReason.map { "\($0) (\(retries)x)" } ?? "\(retries)x"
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
                                            let summary = parts.joined(separator: " ")
                                            NSPasteboard.general.clearContents()
                                            NSPasteboard.general.setString(summary, forType: .string)
                                            copiedRequestID = req.id
                                            Task {
                                                try? await Task.sleep(for: .seconds(1.5))
                                                if copiedRequestID == req.id { copiedRequestID = nil }
                                            }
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
                            }
                            .padding(.horizontal, 18)
                            .padding(.vertical, 12)
                        }
                    }
                    .padding(.vertical, 8)
                }
            }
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

    private func statusFilterLabel(_ status: String) -> String {
        switch status {
        case "ok": return lang.text(zh: "成功", en: "OK")
        case "error": return lang.text(zh: "错误", en: "Error")
        default: return lang.text(zh: "全部状态", en: "All Status")
        }
    }
}
