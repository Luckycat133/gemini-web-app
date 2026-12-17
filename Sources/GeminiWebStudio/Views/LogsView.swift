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

    var body: some View {
        VStack(spacing: 0) {
            controlsBar
                .fixedSize(horizontal: false, vertical: true)
            Divider()
            Group {
                switch selectedTab {
                case .requests:
                    structuredRequestsList
                case .gateway:
                    rawLogList(entries: store.gatewayLogs, source: .gateway)
                case .approver:
                    rawLogList(entries: store.approverLogs, source: .approver)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private var controlsBar: some View {
        HStack(spacing: 10) {
            Picker("Log Source", selection: $selectedTab) {
                ForEach(LogsTab.allCases) { tab in
                    Text(tab.rawValue).tag(tab)
                }
            }
            .labelsHidden()
            .pickerStyle(.segmented)
            .frame(width: 300)

            TextField("Filter…", text: $searchText)
                .textFieldStyle(.roundedBorder)
                .frame(minWidth: 140, maxWidth: 220)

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
                .frame(width: 112)

                Picker("Status", selection: $statusFilter) {
                    Text("All Status").tag("all")
                    Text("OK").tag("ok")
                    Text("Error").tag("error")
                }
                .labelsHidden()
                .frame(width: 100)
            } else {
                Picker("Level", selection: $minLevel) {
                    Text("All Levels").tag(LogLevel.debug)
                    Text("Info+").tag(LogLevel.info)
                    Text("Warn+").tag(LogLevel.warning)
                    Text("Error").tag(LogLevel.error)
                }
                .labelsHidden()
                .frame(width: 104)

                Spacer()

                Button {
                    store.revealLogFile(selectedTab == .gateway ? .gateway : .approver)
                } label: {
                    Label("Reveal in Finder", systemImage: "folder")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }

    private var structuredRequestsList: some View {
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
                List(filtered) { req in
                    HStack(spacing: 12) {
                        Text(Formatters.clockTime(req.timestamp))
                            .font(.system(.caption, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .frame(width: 64, alignment: .leading)

                        StatusBadge(
                            text: req.status == "ok" ? "OK" : (req.errorCode ?? "ERR"),
                            tone: req.status == "ok" ? .positive : .negative
                        )

                        Text(req.model)
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(Color.blue.opacity(0.12), in: RoundedRectangle(cornerRadius: 5))

                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 6) {
                                Text(req.endpoint)
                                    .font(.callout.weight(.medium))
                                if req.stickyHit {
                                    Text("STICKY HIT")
                                        .font(.caption2.weight(.bold))
                                        .foregroundStyle(.green)
                                }
                                if req.toolCallsCount > 0 {
                                    Text("\(req.toolCallsCount) tools")
                                        .font(.caption2)
                                        .foregroundStyle(.blue)
                                }
                            }
                            Text("\(req.transport) · thinking \(req.thinkingLevel) · in \(Formatters.tokens(req.inputTokensEst)) / out \(Formatters.tokens(req.outputTokensEst))" + (req.errorType.map { " · \($0)" } ?? ""))
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }

                        Spacer()

                        VStack(alignment: .trailing, spacing: 2) {
                            Text(Formatters.duration(ms: req.elapsedMs))
                                .font(.callout.weight(.semibold))
                                .monospacedDigit()
                            if req.waitMs > 0 {
                                Text("wait \(Formatters.duration(ms: req.waitMs))")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                    .monospacedDigit()
                            }
                        }
                    }
                    .padding(.vertical, 3)
                }
                .listStyle(.inset)
            }
        }
    }

    private func rawLogList(entries: [ParsedLogEntry], source: LogSource) -> some View {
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
                List(filtered.reversed()) { entry in
                    HStack(alignment: .top, spacing: 10) {
                        if let ts = entry.timestamp {
                            Text(ts)
                                .font(.system(.caption2, design: .monospaced))
                                .foregroundStyle(.secondary)
                                .frame(width: 72, alignment: .leading)
                        }
                        StatusBadge(text: entry.level.rawValue.uppercased(), tone: tone(for: entry.level))
                        VStack(alignment: .leading, spacing: 2) {
                            Text(entry.category)
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(.secondary)
                            Text(entry.message)
                                .font(.system(.caption, design: .monospaced))
                                .textSelection(.enabled)
                        }
                    }
                    .padding(.vertical, 2)
                }
                .listStyle(.inset)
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
