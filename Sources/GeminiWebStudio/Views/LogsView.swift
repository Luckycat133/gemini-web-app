import AppKit
import GeminiWebCoreKit
import SwiftUI

private enum LogsTab: String, CaseIterable, Identifiable {
    case requests = "Requests"
    case gateway = "Gateway"
    case approver = "Approver"

    var id: String { rawValue }
}

struct LogsView: View {
    @Bindable var store: AppStore
    @State private var selectedTab: LogsTab = .requests
    @State private var searchText: String = ""
    @State private var modelFilter: String = "all"
    @State private var statusFilter: String = "all"
    @State private var minLevel: LogLevel = .info
    @State private var isPaused: Bool = false
    @State private var frozenRequests: [GatewayRequestRecord] = []
    @State private var expandedRequestID: String?
    @State private var copiedRequestID: String?
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let palette = GeminiPalette(scheme: colorScheme)
        VStack(alignment: .leading, spacing: 18) {
            GeminiPageHeader(
                title: "Logs & Requests",
                subtitle: "Real-time request telemetry and local daemon logs (zero prompt or cookie content).",
                trailing: {
                    Button {
                        if isPaused {
                            isPaused = false
                        } else {
                            frozenRequests = store.recentRequests
                            isPaused = true
                        }
                    } label: {
                        Label(isPaused ? "Resume Live" : "Pause", systemImage: isPaused ? "play.fill" : "pause.fill")
                    }
                    .buttonStyle(isPaused ? .geminiPrimaryCompact : .geminiTonalCompact)
                }
            )
            .padding(.horizontal, 28)
            .padding(.top, 8)

            // Signature Floating 32px Gemini Search & Filter Pill (zero native grey pickers!)
            GeminiHeroPill {
                HStack(spacing: 10) {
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
                                    .lineLimit(1)
                                    .fixedSize()
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 6)
                                    .background(active ? palette.surfaceChip : Color.clear, in: Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    HStack(spacing: 8) {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 12.5))
                            .foregroundStyle(palette.textTertiary)
                        TextField("Search endpoint, model, or message…", text: $searchText)
                            .textFieldStyle(.plain)
                            .font(.system(size: 13))
                        if !searchText.isEmpty {
                            Button {
                                searchText = ""
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .font(.system(size: 12.5))
                                    .foregroundStyle(palette.textTertiary)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background(palette.surfaceElevated, in: Capsule())

                    if selectedTab == .requests {
                        geminiMenuPill(
                            label: modelFilter == "all" ? "All Models" : modelFilter,
                            palette: palette
                        ) {
                            ForEach(["all", "auto", "hydrogen", "neon", "carbon", "argon"], id: \.self) { m in
                                Button(m == "all" ? "All Models" : m) { modelFilter = m }
                            }
                        }

                        geminiMenuPill(
                            label: statusFilter == "all" ? "All Status" : statusFilter.uppercased(),
                            palette: palette
                        ) {
                            Button("All Status") { statusFilter = "all" }
                            Button("OK") { statusFilter = "ok" }
                            Button("Error") { statusFilter = "error" }
                        }
                    } else {
                        geminiMenuPill(
                            label: levelLabel(minLevel),
                            palette: palette
                        ) {
                            Button("All Levels") { minLevel = .debug }
                            Button("Info+") { minLevel = .info }
                            Button("Warn+") { minLevel = .warning }
                            Button("Error") { minLevel = .error }
                        }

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
                            let isExpanded = expandedRequestID == req.id
                            VStack(alignment: .leading, spacing: 10) {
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
                                        detailField("Request ID", req.id, palette: palette)
                                        detailField("Transport", req.transport, palette: palette)
                                        detailField("Thinking", req.thinkingLevel, palette: palette)
                                        detailField("Tokens", "in \(req.inputTokensEst) / out \(req.outputTokensEst)", palette: palette)
                                        if let errType = req.errorType {
                                            detailField("Error", errType, palette: palette)
                                        }
                                        Spacer()
                                        Button {
                                            let summary = "\(Formatters.clockTime(req.timestamp)) [\(req.status)] \(req.model) \(req.endpoint) id=\(req.id) transport=\(req.transport) elapsed=\(req.elapsedMs)ms wait=\(req.waitMs)ms sticky=\(req.stickyHit)"
                                            NSPasteboard.general.clearContents()
                                            NSPasteboard.general.setString(summary, forType: .string)
                                            copiedRequestID = req.id
                                            Task {
                                                try? await Task.sleep(for: .seconds(1.5))
                                                if copiedRequestID == req.id { copiedRequestID = nil }
                                            }
                                        } label: {
                                            Label(copiedRequestID == req.id ? "Copied" : "Copy", systemImage: copiedRequestID == req.id ? "checkmark" : "doc.on.doc")
                                        }
                                        .buttonStyle(.geminiTonalCompact)
                                    }
                                    .padding(.top, 4)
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

    private func levelLabel(_ level: LogLevel) -> String {
        switch level {
        case .debug: return "All Levels"
        case .info: return "Info+"
        case .success: return "Success+"
        case .warning: return "Warn+"
        case .error: return "Error"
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
