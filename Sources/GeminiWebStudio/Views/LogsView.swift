import AppKit
import GeminiWebCoreKit
import SwiftUI

/// Compatibility alias pointing to `RequestsView`.
typealias LogsView = RequestsView

struct RequestsView: View {
    @Bindable var store: AppStore
    var openServiceLogs: (() -> Void)? = nil
    @State private var searchText: String = ""
    @State private var modelFilter: String = "all"
    @State private var statusFilter: String = "all"
    @State private var isPaused: Bool = false
    @State private var frozenRequests: [GatewayRequestRecord] = []
    @State private var expandedRequestID: String?
    @State private var copiedRequestID: String?
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.studioLang) private var lang

    var body: some View {
        let palette = GeminiPalette(scheme: colorScheme)
        VStack(alignment: .leading, spacing: 18) {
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

            GeminiHeroPill {
                HStack(spacing: 10) {
                    HStack(spacing: 8) {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 12.5))
                            .foregroundStyle(palette.textTertiary)
                        TextField(
                            lang.text(zh: "搜索端点、模型或错误码…", en: "Search endpoint, model, or error…"),
                            text: $searchText
                        )
                        .textFieldStyle(.plain)
                        .font(.system(size: 13))
                        .foregroundStyle(palette.textPrimary)
                        if !searchText.isEmpty {
                            Button {
                                searchText = ""
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .font(.system(size: 12.5))
                                    .foregroundStyle(palette.textTertiary)
                            }
                            .buttonStyle(.plain)
                            .help(lang.text(zh: "清除搜索内容", en: "Clear search"))
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background(palette.surfaceElevated, in: Capsule())
                    .overlay(
                        Capsule()
                            .strokeBorder(palette.glassStroke, lineWidth: 0.5)
                    )

                    geminiMenuPill(
                        label: modelFilter == "all" ? lang.text(zh: "全部模型", en: "All Models") : modelFilter,
                        palette: palette
                    ) {
                        ForEach(["all", "auto", "helium", "neon", "carbon"], id: \.self) { m in
                            Button(m == "all" ? lang.text(zh: "全部模型", en: "All Models") : m) { modelFilter = m }
                        }
                    }

                    geminiMenuPill(
                        label: statusFilterLabel(statusFilter),
                        palette: palette
                    ) {
                        Button(lang.text(zh: "全部状态", en: "All Status")) { statusFilter = "all" }
                        Button(lang.text(zh: "成功", en: "OK")) { statusFilter = "ok" }
                        Button(lang.text(zh: "错误", en: "Error")) { statusFilter = "error" }
                    }
                }
            }
            .padding(.horizontal, 28)

            structuredRequestsList(palette: palette)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(
                    RoundedRectangle(cornerRadius: 28, style: .continuous)
                        .fill(palette.surface)
                        .shadow(color: palette.cardShadowColor, radius: 16, x: 0, y: 4)
                )
                .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 28, style: .continuous)
                        .strokeBorder(palette.glassStroke, lineWidth: 0.6)
                )
                .padding(.horizontal, 28)
                .padding(.bottom, 28)
        }
    }

    private func geminiMenuPill<Content: View>(
        label: String,
        palette: GeminiPalette,
        @ViewBuilder content: () -> Content
    ) -> some View {
        Menu {
            content()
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
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(palette.surfaceChip, in: Capsule())
            .overlay(
                Capsule()
                    .strokeBorder(palette.glassStroke, lineWidth: 0.5)
            )
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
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
                                    Text(Formatters.clockTime(req.timestamp))
                                        .font(.system(size: 12, design: .monospaced))
                                        .foregroundStyle(palette.textTertiary)
                                        .frame(width: 64, alignment: .leading)

                                    StatusBadge(
                                        text: req.status == "ok"
                                            ? lang.text(zh: "成功", en: "OK")
                                            : (req.errorCode ?? lang.text(zh: "错误", en: "ERR")),
                                        tone: req.status == "ok" ? .positive : .negative
                                    )

                                    StatusBadge(text: req.model, tone: .accent)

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
                                        if req.waitMs > 0 {
                                            Text(lang.text(zh: "等待 \(Formatters.duration(ms: req.waitMs))", en: "wait \(Formatters.duration(ms: req.waitMs))"))
                                                .font(.system(size: 11))
                                                .foregroundStyle(palette.textTertiary)
                                                .monospacedDigit()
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

private enum ServiceLogSource: String, CaseIterable, Identifiable {
    case gateway
    case approver

    var id: String { rawValue }

    var logSource: LogSource {
        switch self {
        case .gateway: return .gateway
        case .approver: return .approver
        }
    }

    func title(in lang: ResolvedStudioLanguage) -> String {
        switch self {
        case .gateway: return lang.text(zh: "网关日志", en: "Gateway")
        case .approver: return lang.text(zh: "批准器日志", en: "Approver")
        }
    }
}

struct ServiceLogsView: View {
    @Bindable var store: AppStore
    @State private var source: ServiceLogSource = .gateway
    @State private var searchText: String = ""
    @State private var minLevel: LogLevel = .info
    @State private var isPaused: Bool = false
    @State private var frozenGatewayLogs: [ParsedLogEntry] = []
    @State private var frozenApproverLogs: [ParsedLogEntry] = []
    @State private var copiedLogID: Int?
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.studioLang) private var lang

    var body: some View {
        let palette = GeminiPalette(scheme: colorScheme)
        VStack(alignment: .leading, spacing: 18) {
            GeminiPageHeader(
                title: lang.text(zh: "运行日志", en: "Service Logs"),
                subtitle: lang.text(
                    zh: "本地网关与自动批准器原始日志流（不含任何提示词或 Cookie 内容）。",
                    en: "Raw local gateway and auto-approver logs (zero prompt or cookie content)."
                ),
                trailing: {
                    let activeEntries: [ParsedLogEntry] = {
                        switch source {
                        case .gateway: return isPaused ? frozenGatewayLogs : store.gatewayLogs
                        case .approver: return isPaused ? frozenApproverLogs : store.approverLogs
                        }
                    }()
                    let warnOrErrorCount = activeEntries.filter { $0.level >= .warning }.count
                    HStack(spacing: 8) {
                        if warnOrErrorCount > 0 {
                            Button {
                                minLevel = (minLevel == .warning) ? .info : .warning
                            } label: {
                                Label(
                                    lang.text(zh: "\(warnOrErrorCount) 条告警/错误", en: "\(warnOrErrorCount) warn/err"),
                                    systemImage: "exclamationmark.triangle"
                                )
                            }
                            .buttonStyle(minLevel >= .warning ? .geminiPrimaryCompact : .geminiTonalCompact)
                            .help(
                                minLevel >= .warning
                                    ? lang.text(zh: "恢复显示信息及以上日志", en: "Show Info+ log entries")
                                    : lang.text(zh: "仅筛选警告、拒绝重试与错误日志", en: "Filter to warnings, refusal retries, and errors")
                            )
                        }

                        Button {
                            store.revealLogFile(source.logSource)
                        } label: {
                            Label(
                                lang.text(zh: "在访达中显示", en: "Reveal in Finder"),
                                systemImage: "folder"
                            )
                        }
                        .buttonStyle(.geminiTonalCompact)

                        Button {
                            if isPaused {
                                isPaused = false
                            } else {
                                frozenGatewayLogs = store.gatewayLogs
                                frozenApproverLogs = store.approverLogs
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
            )
            .padding(.horizontal, 28)
            .padding(.top, 8)

            GeminiHeroPill {
                HStack(spacing: 10) {
                    HStack(spacing: 2) {
                        ForEach(ServiceLogSource.allCases) { item in
                            let active = source == item
                            Button {
                                withAnimation(.spring(response: 0.25, dampingFraction: 0.85)) {
                                    source = item
                                }
                            } label: {
                                Text(item.title(in: lang))
                                    .font(.system(size: 12.5, weight: active ? .medium : .regular))
                                    .foregroundStyle(active ? palette.textStrong : palette.textSecondary)
                                    .lineLimit(1)
                                    .fixedSize()
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 6)
                                    .background(active ? palette.surfaceChip : Color.clear, in: Capsule())
                                    .overlay(
                                        Capsule()
                                            .strokeBorder(active ? palette.glassStroke : Color.clear, lineWidth: 0.5)
                                    )
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    HStack(spacing: 8) {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 12.5))
                            .foregroundStyle(palette.textTertiary)
                        TextField(
                            lang.text(zh: "搜索日志分类或消息…", en: "Search category or message…"),
                            text: $searchText
                        )
                        .textFieldStyle(.plain)
                        .font(.system(size: 13))
                        .foregroundStyle(palette.textPrimary)
                        if !searchText.isEmpty {
                            Button {
                                searchText = ""
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .font(.system(size: 12.5))
                                    .foregroundStyle(palette.textTertiary)
                            }
                            .buttonStyle(.plain)
                            .help(lang.text(zh: "清除搜索内容", en: "Clear search"))
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background(palette.surfaceElevated, in: Capsule())
                    .overlay(
                        Capsule()
                            .strokeBorder(palette.glassStroke, lineWidth: 0.5)
                    )

                    Menu {
                        Button(lang.text(zh: "全部级别", en: "All Levels")) { minLevel = .debug }
                        Button(lang.text(zh: "信息+", en: "Info+")) { minLevel = .info }
                        Button(lang.text(zh: "警告+", en: "Warn+")) { minLevel = .warning }
                        Button(lang.text(zh: "错误", en: "Error")) { minLevel = .error }
                    } label: {
                        HStack(spacing: 5) {
                            Text(levelLabel(minLevel))
                                .font(.system(size: 12.5, weight: .medium))
                                .foregroundStyle(palette.textSecondary)
                                .lineLimit(1)
                            Image(systemName: "chevron.down")
                                .font(.system(size: 9.5, weight: .semibold))
                                .foregroundStyle(palette.textTertiary)
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(palette.surfaceChip, in: Capsule())
                        .overlay(
                            Capsule()
                                .strokeBorder(palette.glassStroke, lineWidth: 0.5)
                        )
                    }
                    .menuStyle(.borderlessButton)
                    .menuIndicator(.hidden)
                    .fixedSize()
                }
            }
            .padding(.horizontal, 28)

            let entries: [ParsedLogEntry] = {
                switch source {
                case .gateway: return isPaused ? frozenGatewayLogs : store.gatewayLogs
                case .approver: return isPaused ? frozenApproverLogs : store.approverLogs
                }
            }()

            rawLogList(entries: entries, source: source.logSource, palette: palette)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(
                    RoundedRectangle(cornerRadius: 28, style: .continuous)
                        .fill(palette.surface)
                        .shadow(color: palette.cardShadowColor, radius: 16, x: 0, y: 4)
                )
                .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 28, style: .continuous)
                        .strokeBorder(palette.glassStroke, lineWidth: 0.6)
                )
                .padding(.horizontal, 28)
                .padding(.bottom, 28)
        }
    }

    private func rawLogList(entries: [ParsedLogEntry], source: LogSource, palette: GeminiPalette) -> some View {
        let filtered = entries.filter { entry in
            if entry.level < minLevel { return false }
            if !searchText.isEmpty {
                let q = searchText.lowercased()
                if !entry.message.lowercased().contains(q) && !entry.category.lowercased().contains(q) {
                    return false
                }
            }
            return true
        }

        return Group {
            if filtered.isEmpty {
                ContentUnavailableView(
                    lang.text(zh: "没有匹配的日志条目", en: "No Matching Log Entries"),
                    systemImage: "doc.text",
                    description: Text(
                        lang.text(
                            zh: "请调整日志级别或搜索条件，或在访达中显示原始 \(sourceName(source)) 日志文件。",
                            en: "Adjust the level or search filter, or reveal the raw \(sourceName(source)) log file in Finder."
                        )
                    )
                )
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        let reversed = Array(filtered.reversed())
                        ForEach(Array(reversed.enumerated()), id: \.element.id) { idx, entry in
                            if idx > 0 {
                                Divider().overlay(palette.dividerSubtle)
                            }
                            HStack(alignment: .top, spacing: 10) {
                                if let ts = entry.timestamp {
                                    Text(ts)
                                        .font(.system(size: 11.5, design: .monospaced))
                                        .foregroundStyle(palette.textTertiary)
                                        .frame(width: 72, alignment: .leading)
                                }
                                StatusBadge(text: levelBadgeText(entry.level), tone: tone(for: entry.level))
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(entry.category)
                                        .font(.system(size: 11.5, weight: .medium))
                                        .foregroundStyle(palette.textSecondary)
                                    Text(entry.message)
                                        .font(.system(size: 12, design: .monospaced))
                                        .foregroundStyle(palette.textPrimary)
                                        .textSelection(.enabled)
                                }
                                Spacer(minLength: 6)
                                if entry.level >= .warning {
                                    Button {
                                        NSPasteboard.general.clearContents()
                                        NSPasteboard.general.setString(entry.rawLine, forType: .string)
                                        copiedLogID = entry.id
                                        Task {
                                            try? await Task.sleep(for: .seconds(1.5))
                                            if copiedLogID == entry.id { copiedLogID = nil }
                                        }
                                    } label: {
                                        Image(systemName: copiedLogID == entry.id ? "checkmark" : "doc.on.doc")
                                            .font(.system(size: 11, weight: .medium))
                                            .foregroundStyle(copiedLogID == entry.id ? palette.positive : palette.textTertiary)
                                            .frame(width: 24, height: 24)
                                            .contentShape(Rectangle())
                                    }
                                    .buttonStyle(.plain)
                                    .help(lang.text(zh: "复制原始日志行", en: "Copy raw log line"))
                                }
                            }
                            .padding(.horizontal, 18)
                            .padding(.vertical, 10)
                        }
                    }
                    .padding(.vertical, 8)
                }
            }
        }
    }

    private func sourceName(_ source: LogSource) -> String {
        switch source {
        case .gateway: return lang.text(zh: "API 网关", en: "API Gateway")
        case .approver: return lang.text(zh: "自动批准器", en: "Auto-Approver")
        }
    }

    private func levelLabel(_ level: LogLevel) -> String {
        switch level {
        case .debug: return lang.text(zh: "全部级别", en: "All Levels")
        case .info: return lang.text(zh: "信息+", en: "Info+")
        case .success: return lang.text(zh: "成功+", en: "Success+")
        case .warning: return lang.text(zh: "警告+", en: "Warn+")
        case .error: return lang.text(zh: "错误", en: "Error")
        }
    }

    private func levelBadgeText(_ level: LogLevel) -> String {
        switch level {
        case .debug: return lang.text(zh: "调试", en: "DEBUG")
        case .info: return lang.text(zh: "信息", en: "INFO")
        case .success: return lang.text(zh: "成功", en: "SUCCESS")
        case .warning: return lang.text(zh: "警告", en: "WARNING")
        case .error: return lang.text(zh: "错误", en: "ERROR")
        }
    }

    private func tone(for level: LogLevel) -> StatusTone {
        switch level {
        case .debug, .info: return .neutral
        case .success: return .positive
        case .warning: return .warning
        case .error: return .negative
        }
    }
}
