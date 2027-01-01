import AppKit
import GeminiWebCoreKit
import SwiftUI

extension ServiceLogsView {
    func rawLogList(entries: [ParsedLogEntry], source: LogSource, palette: GeminiPalette) -> some View {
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

    func sourceName(_ source: LogSource) -> String {
        switch source {
        case .gateway: return lang.text(zh: "API 网关", en: "API Gateway")
        case .approver: return lang.text(zh: "自动批准器", en: "Auto-Approver")
        }
    }

    func levelLabel(_ level: LogLevel) -> String {
        switch level {
        case .debug: return lang.text(zh: "全部级别", en: "All Levels")
        case .info: return lang.text(zh: "信息+", en: "Info+")
        case .success: return lang.text(zh: "成功+", en: "Success+")
        case .warning: return lang.text(zh: "警告+", en: "Warn+")
        case .error: return lang.text(zh: "错误", en: "Error")
        }
    }

    func levelBadgeText(_ level: LogLevel) -> String {
        switch level {
        case .debug: return lang.text(zh: "调试", en: "DEBUG")
        case .info: return lang.text(zh: "信息", en: "INFO")
        case .success: return lang.text(zh: "成功", en: "SUCCESS")
        case .warning: return lang.text(zh: "警告", en: "WARNING")
        case .error: return lang.text(zh: "错误", en: "ERROR")
        }
    }

    func tone(for level: LogLevel) -> StatusTone {
        switch level {
        case .debug, .info: return .neutral
        case .success: return .positive
        case .warning: return .warning
        case .error: return .negative
        }
    }
}
