import AppKit
import GeminiWebCoreKit
import SwiftUI

enum ServiceLogSource: String, CaseIterable, Identifiable {
    case gateway, approver
    var id: String { rawValue }
    var logSource: LogSource { self == .gateway ? .gateway : .approver }
    func title(in lang: ResolvedStudioLanguage) -> String {
        self == .gateway ? lang.text(zh: "网关日志", en: "Gateway") : lang.text(zh: "批准器日志", en: "Approver")
    }
}

struct ServiceLogsView: View {
    @Bindable var store: AppStore
    @State private var source: ServiceLogSource = .gateway
    @State private var searchText = ""
    @State private var minLevel: LogLevel = .info
    @State private var isPaused = false
    @State private var frozenGatewayLogs: [ParsedLogEntry] = []
    @State private var frozenApproverLogs: [ParsedLogEntry] = []
    @State private var copiedLogID: Int?
    @State private var copiedDiagnostics = false
    @State private var copyResetTask: Task<Void, Never>? = nil
    @State private var diagnosticsCopyTask: Task<Void, Never>? = nil
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.studioLang) private var lang

    private var activeEntries: [ParsedLogEntry] {
        source == .gateway ? (isPaused ? frozenGatewayLogs : store.gatewayLogs) : (isPaused ? frozenApproverLogs : store.approverLogs)
    }

    var body: some View {
        let palette = GeminiPalette(scheme: colorScheme)
        let entries = activeEntries
        let warnOrErrorCount = entries.filter { $0.level >= .warning }.count

        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                StudioSegmentedControl(options: ServiceLogSource.allCases, selection: $source, label: { $0.title(in: lang) }, compact: true)
                StudioSearchField(placeholder: lang.text(zh: "搜索日志分类或消息…", en: "Search category or message…"), text: $searchText).frame(minWidth: 180)
                StudioFilterPopover(options: [LogLevel.debug, .info, .warning, .error], selection: $minLevel, label: levelLabel)
                logActionButtons(warnOrErrorCount: warnOrErrorCount, palette: palette)
            }
            .padding(.horizontal, 12).padding(.vertical, 9)
            .frame(maxWidth: .infinity, alignment: .leading)
            .studioSurface(palette, cornerRadius: 10, elevated: false)
            .padding(.horizontal, 28)

            rawLogList(entries: entries, source: source.logSource, palette: palette)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(palette.surface).shadow(color: palette.cardShadowColor, radius: 10, x: 0, y: 3))
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(palette.cardBorderGradient, lineWidth: 0.75))
                .padding(.horizontal, 28).padding(.bottom, 28)
        }
        .onAppear { store.setActiveLogSource(source.logSource) }
        .onChange(of: source) { _, newSource in store.setActiveLogSource(newSource.logSource) }
        .onDisappear {
            copyResetTask?.cancel()
            copyResetTask = nil
            diagnosticsCopyTask?.cancel()
            diagnosticsCopyTask = nil
        }
    }

    private func logActionButtons(warnOrErrorCount: Int, palette: GeminiPalette) -> some View {
        HStack(spacing: 8) {
            if warnOrErrorCount > 0 {
                Button { minLevel = (minLevel == .warning) ? .info : .warning } label: {
                    Label(lang.text(zh: "\(warnOrErrorCount) 条告警/错误", en: "\(warnOrErrorCount) warn/err"), systemImage: "exclamationmark.triangle")
                }
                .buttonStyle(minLevel >= .warning ? .geminiPrimaryCompact : .geminiTonalCompact)
                .help(minLevel >= .warning ? lang.text(zh: "恢复显示信息及以上日志", en: "Show Info+ log entries") : lang.text(zh: "仅筛选警告、拒绝重试与错误日志", en: "Filter to warnings, refusal retries, and errors"))
            }
            compactIconButton(symbol: copiedDiagnostics ? "checkmark" : "stethoscope", tint: copiedDiagnostics ? palette.positive : palette.textSecondary, help: lang.text(zh: "复制诊断", en: "Copy Diagnostics"), palette: palette, action: copyDiagnostics)
            compactIconButton(symbol: "folder", tint: palette.textSecondary, help: lang.text(zh: "在访达中显示", en: "Reveal in Finder"), palette: palette) { store.revealLogFile(source.logSource) }
            Button {
                if isPaused {
                    isPaused = false
                } else {
                    frozenGatewayLogs = store.gatewayLogs
                    frozenApproverLogs = store.approverLogs
                    isPaused = true
                }
            } label: {
                Label(isPaused ? lang.text(zh: "恢复实时", en: "Resume Live") : lang.text(zh: "暂停", en: "Pause"), systemImage: isPaused ? "play.fill" : "pause.fill")
            }.buttonStyle(isPaused ? .geminiPrimaryCompact : .geminiTonalCompact)
        }
    }

    private func compactIconButton(symbol: String, tint: Color, help: String, palette: GeminiPalette, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 12, weight: .medium)).foregroundStyle(tint)
                .frame(width: 28, height: 28)
                .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(palette.surfaceChip))
                .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(palette.glassStroke, lineWidth: 0.5))
        }
        .buttonStyle(.plain).help(help).accessibilityLabel(help)
    }

    private func rawLogList(entries: [ParsedLogEntry], source: LogSource, palette: GeminiPalette) -> some View {
        let filtered = entries.filter { entry in
            guard entry.level >= minLevel else { return false }
            guard !searchText.isEmpty else { return true }
            let q = searchText.lowercased()
            return entry.message.lowercased().contains(q) || entry.category.lowercased().contains(q)
        }
        let srcName = source == .gateway ? lang.text(zh: "API 网关", en: "API Gateway") : lang.text(zh: "自动批准器", en: "Auto-Approver")
        return Group {
            if filtered.isEmpty {
                ContentUnavailableView(
                    lang.text(zh: "没有匹配的日志条目", en: "No Matching Log Entries"), systemImage: "doc.text",
                    description: Text(lang.text(zh: "请调整日志级别或搜索条件，或在访达中显示原始 \(srcName) 日志文件。", en: "Adjust the level or search filter, or reveal the raw \(srcName) log file in Finder."))
                )
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(Array(filtered.reversed().enumerated()), id: \.element.id) { idx, entry in
                            if idx > 0 { Divider().overlay(palette.dividerSubtle) }
                            HStack(alignment: .top, spacing: 10) {
                                Text(entry.timestamp ?? "—").font(.system(size: 11.5, design: .monospaced)).foregroundStyle(palette.textTertiary).frame(width: 72, alignment: .leading)
                                StatusBadge(text: levelBadgeText(entry.level), tone: tone(for: entry.level))
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(entry.category).font(.system(size: 11.5, weight: .medium)).foregroundStyle(palette.textSecondary)
                                    Text(entry.message).font(.system(size: 12, design: .monospaced)).foregroundStyle(palette.textPrimary).textSelection(.enabled)
                                }
                                Spacer(minLength: 6)
                                if entry.level >= .warning {
                                    Button {
                                        NSPasteboard.copyString(entry.rawLine)
                                        copiedLogID = entry.id
                                        copyResetTask?.cancel()
                                        copyResetTask = Task {
                                            try? await Task.sleep(for: .seconds(1.5))
                                            if !Task.isCancelled, copiedLogID == entry.id { copiedLogID = nil }
                                        }
                                    } label: {
                                        Image(systemName: copiedLogID == entry.id ? "checkmark" : "doc.on.doc").font(.system(size: 11, weight: .medium))
                                            .foregroundStyle(copiedLogID == entry.id ? palette.positive : palette.textTertiary).frame(width: 24, height: 24).contentShape(Rectangle())
                                    }
                                    .buttonStyle(.plain)
                                    .help(lang.text(zh: "复制原始日志行", en: "Copy raw log line"))
                                    .accessibilityLabel(lang.text(zh: "复制原始日志行", en: "Copy raw log line"))
                                }
                            }
                            .padding(.horizontal, 18).padding(.vertical, 10)
                        }
                    }.padding(.vertical, 8)
                }
            }
        }
    }

    private func copyDiagnostics() {
        NSPasteboard.copyString(store.sanitizedDiagnosticsReport())
        copiedDiagnostics = true
        diagnosticsCopyTask?.cancel()
        diagnosticsCopyTask = Task {
            try? await Task.sleep(for: .seconds(1.5))
            if !Task.isCancelled { copiedDiagnostics = false }
        }
    }

    private func levelLabel(_ level: LogLevel) -> String {
        switch level {
        case .debug: lang.text(zh: "全部级别", en: "All Levels")
        case .info: lang.text(zh: "信息+", en: "Info+")
        case .success: lang.text(zh: "成功+", en: "Success+")
        case .warning: lang.text(zh: "警告+", en: "Warn+")
        case .error: lang.text(zh: "错误", en: "Error")
        }
    }

    private func levelBadgeText(_ level: LogLevel) -> String {
        switch level {
        case .debug: lang.text(zh: "调试", en: "DEBUG")
        case .info: lang.text(zh: "信息", en: "INFO")
        case .success: lang.text(zh: "成功", en: "SUCCESS")
        case .warning: lang.text(zh: "警告", en: "WARNING")
        case .error: lang.text(zh: "错误", en: "ERROR")
        }
    }

    private func tone(for level: LogLevel) -> StatusTone {
        switch level {
        case .debug, .info: .neutral
        case .success: .positive
        case .warning: .warning
        case .error: .negative
        }
    }
}
