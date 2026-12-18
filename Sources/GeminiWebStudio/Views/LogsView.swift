import GeminiWebCoreKit
import SwiftUI

private enum LogsTab: String, CaseIterable, Identifiable {
    case requests = "Requests"
    case gateway = "Gateway Log"
    case approver = "Approver Log"

    var id: String { rawValue }
}

struct LogsView: View {
    @Bindable var store: AppStore
    @State private var selectedTab: LogsTab = .requests
    @State private var searchText: String = ""
    @State private var modelFilter: String = "all"
    @State private var statusFilter: String = "all"
    @State private var minLevel: LogLevel = .info
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let palette = GeminiPalette(scheme: colorScheme)
        VStack(alignment: .leading, spacing: 18) {
            GeminiPageHeader(
                title: "Logs & Requests",
                subtitle: "Real-time request telemetry and local daemon logs (zero prompt or cookie content)."
            )
            .padding(.horizontal, 28)
            .padding(.top, 8)

            // Signature Floating 32px Gemini Search & Filter Pill
            GeminiHeroPill {
                HStack(spacing: 12) {
                    // Pill segment tabs
                    HStack(spacing: 2) {
                        ForEach(LogsTab.allCases) { tab in
                            let active = selectedTab == tab
                            Button {
                                withAnimation(.spring(response: 0.25, dampingFraction: 0.85)) {
                                    selectedTab = tab
                                }
                            } label: {
                                Text(tab.rawValue)
                                    .font(.system(size: 12.5, weight: active ? .medium : .regular))
                                    .foregroundStyle(active ? palette.textStrong : palette.textSecondary)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 6)
                                    .background(active ? palette.surfaceChip : Color.clear, in: Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    HStack(spacing: 8) {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 13))
                            .foregroundStyle(palette.textTertiary)
                        TextField("Search endpoint, model, or message…", text: $searchText)
                            .textFieldStyle(.plain)
                            .font(.system(size: 13.5))
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background(palette.surfaceElevated, in: Capsule())

                    if selectedTab == .requests {
                        Picker("Model", selection: $modelFilter) {
                            Text("All Models").tag("all")
                            Text("auto").tag("auto")
                            Text("hydrogen").tag("hydrogen")
                            Text("neon").tag("neon")
                            Text("carbon").tag("carbon")
                            Text("argon").tag("argon")
                        }
                        .labelsHidden()
                        .frame(width: 108)

                        Picker("Status", selection: $statusFilter) {
                            Text("All").tag("all")
                            Text("OK").tag("ok")
                            Text("Error").tag("error")
                        }
                        .labelsHidden()
                        .frame(width: 82)
                    } else {
                        Picker("Level", selection: $minLevel) {
                            Text("All").tag(LogLevel.debug)
                            Text("Info+").tag(LogLevel.info)
                            Text("Warn+").tag(LogLevel.warning)
                            Text("Error").tag(LogLevel.error)
                        }
                        .labelsHidden()
                        .frame(width: 90)

                        Button {
                            store.revealLogFile(selectedTab == .gateway ? .gateway : .approver)
                        } label: {
                            Label("Finder", systemImage: "folder")
                        }
                        .buttonStyle(.geminiTonalCompact)
                    }
                }
            }
            .padding(.horizontal, 28)

            // Clean borderless 28px log surface
            Group {
                switch selectedTab {
                case .requests:
                    structuredRequestsList(palette: palette)
                case .gateway:
                    rawLogList(entries: store.gatewayLogs, source: .gateway, palette: palette)
                case .approver:
                    rawLogList(entries: store.approverLogs, source: .approver, palette: palette)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(
                RoundedRectangle(cornerRadius: 28, style: .continuous)
                    .fill(palette.surface)
                    .shadow(color: palette.cardShadowColor, radius: 16, x: 0, y: 4)
            )
            .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
            .padding(.horizontal, 28)
            .padding(.bottom, 28)
        }
    }

    private func structuredRequestsList(palette: GeminiPalette) -> some View {
        let filtered = store.recentRequests.filter { row in
            if modelFilter != "all" {
                let rowModel = row.model.lowercased()
                if rowModel != modelFilter && !rowModel.hasSuffix("-\(modelFilter)") {
                    return false
                }
            }
            if statusFilter != "all" && row.status.lowercased() != statusFilter {
                return false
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
                    "No Matching Requests",
                    systemImage: "tray",
                    description: Text("Recent gateway requests appear here in real time (metadata only, zero prompt content).")
                )
            } else {
                ScrollView {
                    LazyVStack(spacing: 8) {
                        ForEach(filtered) { req in
                            HStack(spacing: 12) {
                                Text(Formatters.clockTime(req.timestamp))
                                    .font(.system(size: 12, design: .monospaced))
                                    .foregroundStyle(palette.textTertiary)
                                    .frame(width: 64, alignment: .leading)

                                StatusBadge(
                                    text: req.status == "ok" ? "OK" : (req.errorCode ?? "ERR"),
                                    tone: req.status == "ok" ? .positive : .negative
                                )

                                StatusBadge(text: req.model, tone: .accent)

                                VStack(alignment: .leading, spacing: 2) {
                                    HStack(spacing: 8) {
                                        Text(req.endpoint)
                                            .font(.system(size: 13.5, weight: .medium))
                                            .foregroundStyle(palette.textPrimary)
                                        if req.stickyHit {
                                            Text("Sticky Hit")
                                                .font(.system(size: 11, weight: .medium))
                                                .foregroundStyle(palette.positive)
                                        }
                                        if req.toolCallsCount > 0 {
                                            Text("\(req.toolCallsCount) tools")
                                                .font(.system(size: 11, weight: .medium))
                                                .foregroundStyle(palette.blue)
                                        }
                                    }
                                    Text("\(req.transport) · thinking \(req.thinkingLevel) · in \(Formatters.tokens(req.inputTokensEst)) / out \(Formatters.tokens(req.outputTokensEst))" + (req.errorType.map { " · \($0)" } ?? ""))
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
                                        Text("wait \(Formatters.duration(ms: req.waitMs))")
                                            .font(.system(size: 11))
                                            .foregroundStyle(palette.textTertiary)
                                            .monospacedDigit()
                                    }
                                }
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 11)
                            .background(palette.surfaceElevated, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                        }
                    }
                    .padding(16)
                }
            }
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
                    "No Matching Log Entries",
                    systemImage: "doc.text",
                    description: Text("Adjust the level or search filter, or reveal the raw \(source.displayName) log file in Finder.")
                )
            } else {
                ScrollView {
                    LazyVStack(spacing: 8) {
                        ForEach(filtered.reversed()) { entry in
                            HStack(alignment: .top, spacing: 10) {
                                if let ts = entry.timestamp {
                                    Text(ts)
                                        .font(.system(size: 11.5, design: .monospaced))
                                        .foregroundStyle(palette.textTertiary)
                                        .frame(width: 72, alignment: .leading)
                                }
                                StatusBadge(text: entry.level.rawValue.uppercased(), tone: tone(for: entry.level))
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(entry.category)
                                        .font(.system(size: 11.5, weight: .medium))
                                        .foregroundStyle(palette.textSecondary)
                                    Text(entry.message)
                                        .font(.system(size: 12, design: .monospaced))
                                        .foregroundStyle(palette.textPrimary)
                                        .textSelection(.enabled)
                                }
                                Spacer(minLength: 0)
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 10)
                            .background(palette.surfaceElevated, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                        }
                    }
                    .padding(16)
                }
            }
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
