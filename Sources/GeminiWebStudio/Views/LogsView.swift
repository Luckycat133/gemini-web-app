import AppKit
import GeminiWebCoreKit
import SwiftUI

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
    var embedded: Bool = false
    @State private var source: ServiceLogSource = .gateway
    @State private var searchText: String = ""
    @State private var minLevel: LogLevel = .info
    @State private var showLevelPopover: Bool = false
    @State private var isPaused: Bool = false
    @State private var frozenGatewayLogs: [ParsedLogEntry] = []
    @State private var frozenApproverLogs: [ParsedLogEntry] = []
    @State private var copiedLogID: Int?
    @State private var copiedDiagnostics: Bool = false
    @State private var copyResetTask: Task<Void, Never>? = nil
    @State private var diagnosticsCopyTask: Task<Void, Never>? = nil
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.studioLang) private var lang

    var body: some View {
        let palette = GeminiPalette(scheme: colorScheme)
        VStack(alignment: .leading, spacing: 14) {
            if !embedded {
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
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(store.sanitizedDiagnosticsReport(), forType: .string)
                            copiedDiagnostics = true
                            diagnosticsCopyTask?.cancel()
                            diagnosticsCopyTask = Task {
                                try? await Task.sleep(for: .seconds(1.5))
                                guard !Task.isCancelled else { return }
                                copiedDiagnostics = false
                            }
                        } label: {
                            Label(
                                copiedDiagnostics
                                    ? lang.text(zh: "已复制", en: "Copied")
                                    : lang.text(zh: "复制诊断", en: "Copy Diagnostics"),
                                systemImage: copiedDiagnostics ? "checkmark" : "stethoscope"
                            )
                        }
                        .buttonStyle(.geminiTonalCompact)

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
            }

            let activeEntries: [ParsedLogEntry] = {
                switch source {
                case .gateway: return isPaused ? frozenGatewayLogs : store.gatewayLogs
                case .approver: return isPaused ? frozenApproverLogs : store.approverLogs
                }
            }()
            let warnOrErrorCount = activeEntries.filter { $0.level >= .warning }.count

            HStack(spacing: 10) {
                StudioSegmentedControl(
                    options: ServiceLogSource.allCases,
                    selection: $source,
                    label: { $0.title(in: lang) },
                    compact: true
                )

                StudioSearchField(
                    placeholder: lang.text(zh: "搜索日志分类或消息…", en: "Search category or message…"),
                    text: $searchText
                )
                .frame(minWidth: 180)

                Button {
                    showLevelPopover.toggle()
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
                .popover(isPresented: $showLevelPopover, arrowEdge: .bottom) {
                    VStack(alignment: .leading, spacing: 2) {
                        ForEach([LogLevel.debug, .info, .warning, .error], id: \.self) { lvl in
                            Button {
                                minLevel = lvl
                                showLevelPopover = false
                            } label: {
                                HStack(spacing: 8) {
                                    Text(levelLabel(lvl))
                                        .font(.system(size: 12.5, weight: minLevel == lvl ? .semibold : .regular))
                                        .foregroundStyle(palette.textPrimary)
                                    Spacer(minLength: 12)
                                    if minLevel == lvl {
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
                                        .fill(minLevel == lvl ? palette.blue.opacity(0.12) : Color.clear)
                                )
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(6)
                    .frame(minWidth: 148)
                }

                if embedded {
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
                    }

                    Button {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(store.sanitizedDiagnosticsReport(), forType: .string)
                        copiedDiagnostics = true
                        diagnosticsCopyTask?.cancel()
                        diagnosticsCopyTask = Task {
                            try? await Task.sleep(for: .seconds(1.5))
                            guard !Task.isCancelled else { return }
                            copiedDiagnostics = false
                        }
                    } label: {
                        Image(systemName: copiedDiagnostics ? "checkmark" : "stethoscope")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(copiedDiagnostics ? palette.positive : palette.textSecondary)
                            .frame(width: 28, height: 28)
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
                    .help(lang.text(zh: "复制诊断", en: "Copy Diagnostics"))
                    .accessibilityLabel(lang.text(zh: "复制诊断", en: "Copy Diagnostics"))

                    Button {
                        store.revealLogFile(source.logSource)
                    } label: {
                        Image(systemName: "folder")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(palette.textSecondary)
                            .frame(width: 28, height: 28)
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
                    .help(lang.text(zh: "在访达中显示", en: "Reveal in Finder"))
                    .accessibilityLabel(lang.text(zh: "在访达中显示", en: "Reveal in Finder"))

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

            let entries: [ParsedLogEntry] = {
                switch source {
                case .gateway: return isPaused ? frozenGatewayLogs : store.gatewayLogs
                case .approver: return isPaused ? frozenApproverLogs : store.approverLogs
                }
            }()

            rawLogList(entries: entries, source: source.logSource, palette: palette)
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
        .onDisappear {
            copyResetTask?.cancel()
            copyResetTask = nil
            diagnosticsCopyTask?.cancel()
            diagnosticsCopyTask = nil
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
                                Text(entry.timestamp ?? "—")
                                    .font(.system(size: 11.5, design: .monospaced))
                                    .foregroundStyle(palette.textTertiary)
                                    .frame(width: 72, alignment: .leading)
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
                                        copyResetTask?.cancel()
                                        copyResetTask = Task {
                                            try? await Task.sleep(for: .seconds(1.5))
                                            guard !Task.isCancelled else { return }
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
                                    .accessibilityLabel(lang.text(zh: "复制原始日志行", en: "Copy raw log line"))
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
