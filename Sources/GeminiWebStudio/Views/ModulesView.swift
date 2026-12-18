import AppKit
import GeminiWebCoreKit
import SwiftUI

struct ModulesView: View {
    @Bindable var store: AppStore
    let openScheduler: () -> Void

    @State private var showApproverSheet = false
    @State private var draftApproverConfig = ApproverConfig()
    @State private var showMCPSheet = false
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                GeminiPageHeader(
                    title: "Modules",
                    subtitle: "Install, start, stop, or configure API, MCP, and Auto-Approver independently while keeping logs and config safe."
                )

                ForEach(ModuleKind.allCases) { kind in
                    let status = store.modules.first(where: { $0.kind == kind }) ?? ModuleStatus(
                        kind: kind,
                        binaryPath: nil,
                        binaryInstalled: false,
                        serviceInstalled: false,
                        state: .notInstalled
                    )
                    moduleCard(status)
                }

                webTaskApproverCard
            }
            .padding(.horizontal, 28)
            .padding(.top, 8)
            .padding(.bottom, 32)
        }
        .sheet(isPresented: $showApproverSheet) {
            approverConfigSheet
        }
        .sheet(isPresented: $showMCPSheet) {
            mcpSnippetSheet
        }
    }

    private func moduleCard(_ mod: ModuleStatus) -> some View {
        let palette = GeminiPalette(scheme: colorScheme)
        let isBusy = store.mutatingModules.contains(mod.kind)
        return SectionCard(
            title: mod.kind.displayName,
            subtitle: mod.kind == .api
                ? "Local Anthropic & OpenAI HTTP API (\(store.gatewayBaseURL))"
                : mod.kind.subtitle,
            trailing: {
                StatusBadge(text: badgeText(mod.state), tone: badgeTone(mod.state))
            }
        ) {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 14) {
                    infoTile("Binary", mod.binaryPath ?? "Not found in ~/.local/bin", palette: palette)
                    if let version = mod.version, !version.isEmpty {
                        infoTile("Version", version, palette: palette)
                    }
                    if let pid = mod.pid {
                        infoTile("PID", "\(pid)", palette: palette)
                    }
                    if let label = mod.kind.launchAgentLabel {
                        infoTile("LaunchAgent", mod.serviceInstalled ? label : "Not installed", palette: palette)
                    }
                }

                if let detail = mod.detail, !detail.isEmpty {
                    Text(detail)
                        .font(.system(size: 12.5))
                        .foregroundStyle(palette.textSecondary)
                }

                if mod.kind == .mcp && !store.mcpClients.isEmpty {
                    HStack(spacing: 8) {
                        ForEach(store.mcpClients) { client in
                            StatusBadge(
                                text: "\(client.name): \(client.registered ? "Registered" : (client.detected ? "Detected" : "Not found"))",
                                tone: client.registered ? .positive : (client.detected ? .warning : .neutral)
                            )
                        }
                    }
                }

                HStack(spacing: 10) {
                    if isBusy {
                        ProgressView().controlSize(.small)
                        Text("Applying action…")
                            .font(.system(size: 12.5))
                            .foregroundStyle(palette.textSecondary)
                    } else if !mod.binaryInstalled {
                        Button {
                            Task { await store.installModuleCLI(mod.kind) }
                        } label: {
                            Label("Install \(mod.kind.displayName) CLI", systemImage: "arrow.down.circle")
                        }
                        .buttonStyle(.geminiPrimary)

                        if mod.kind == .mcp {
                            Button("View JSON Snippet") {
                                showMCPSheet = true
                            }
                            .buttonStyle(.geminiGhost)
                        }
                    } else if mod.kind == .mcp {
                        Button("Register in Clients") {
                            Task { await store.performModuleAction(.mcp, action: .install) }
                        }
                        .buttonStyle(.geminiPrimary)

                        Button("Unregister") {
                            Task { await store.performModuleAction(.mcp, action: .uninstall) }
                        }
                        .buttonStyle(.geminiTonal)

                        Button("Upgrade CLI") {
                            Task { await store.installModuleCLI(.mcp) }
                        }
                        .buttonStyle(.geminiTonal)

                        Button("View JSON Snippet") {
                            showMCPSheet = true
                        }
                        .buttonStyle(.geminiGhost)
                    } else {
                        if !mod.serviceInstalled {
                            Button("Install Service") {
                                Task { await store.performModuleAction(mod.kind, action: .install) }
                            }
                            .buttonStyle(.geminiPrimary)
                        } else {
                            if mod.state == .running {
                                Button("Restart") {
                                    Task { await store.performModuleAction(mod.kind, action: .restart) }
                                }
                                .buttonStyle(.geminiPrimary)

                                Button("Stop") {
                                    Task { await store.performModuleAction(mod.kind, action: .stop) }
                                }
                                .buttonStyle(.geminiTonal)
                            } else {
                                Button("Start") {
                                    Task { await store.performModuleAction(mod.kind, action: .start) }
                                }
                                .buttonStyle(.geminiPrimary)
                            }

                            Button("Uninstall", role: .destructive) {
                                Task { await store.performModuleAction(mod.kind, action: .uninstall) }
                            }
                            .buttonStyle(.geminiDestructive)
                        }

                        Spacer()

                        Button("Upgrade CLI") {
                            Task { await store.installModuleCLI(mod.kind) }
                        }
                        .buttonStyle(.geminiTonal)

                        if mod.kind == .api {
                            Button("Scheduler Settings") {
                                openScheduler()
                            }
                            .buttonStyle(.geminiTonal)
                        } else if mod.kind == .approve {
                            Button("Configure Rules") {
                                draftApproverConfig = store.approverConfig
                                showApproverSheet = true
                            }
                            .buttonStyle(.geminiTonal)
                        }
                    }
                }
            }
        }
    }

    private var approverConfigSheet: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Mac Auto-Approver Configuration")
                .font(.system(size: 20, weight: .light))
            Text("Saved atomically to ~/.config/gemini-auto-approver/config.json")
                .font(.system(size: 12.5))
                .foregroundStyle(.secondary)

            Form {
                Picker("Accessibility Backend", selection: $draftApproverConfig.backend) {
                    Text("Auto (Native when trusted, else cua-driver)").tag("auto")
                    Text("Native macOS AX (fastest, <1s)").tag("native")
                    Text("cua-driver").tag("cua-driver")
                }

                HStack {
                    Text("Poll Interval")
                    Slider(value: $draftApproverConfig.interval, in: 1.0...15.0, step: 0.5)
                    Text(String(format: "%.1fs", draftApproverConfig.interval))
                        .monospacedDigit()
                        .frame(width: 42, alignment: .trailing)
                }

                Toggle("Prefer Persistent Allow (Always / Conversation)", isOn: $draftApproverConfig.preferPersistentAllow)
                Toggle("Approve All Confirmation Buttons (Multilingual)", isOn: $draftApproverConfig.approveAllButtons)
                Toggle("Skip Clarification / Question Cards", isOn: $draftApproverConfig.skipQuestions)
                Toggle("Restore Original Sidebar Tab After Background Click", isOn: $draftApproverConfig.restoreTab)
                Toggle("Require Local-Machine Context Binding", isOn: $draftApproverConfig.requireLocalContext)
                Toggle("Allow Cards Inside Delete-Labeled Groups", isOn: $draftApproverConfig.allowDeleteGroup)
            }
            .formStyle(.grouped)

            HStack {
                Spacer()
                Button("Cancel") { showApproverSheet = false }
                    .buttonStyle(.geminiTonal)
                    .keyboardShortcut(.cancelAction)
                Button("Save & Restart Approver") {
                    let updated = draftApproverConfig
                    showApproverSheet = false
                    Task { await store.saveApproverConfig(updated, restartIfRunning: true) }
                }
                .buttonStyle(.geminiPrimary)
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(24)
        .frame(width: 520, height: 480)
    }

    private var mcpSnippetSheet: some View {
        let palette = GeminiPalette(scheme: colorScheme)
        let snippet = store.mcpConfigSnippet()
        return VStack(alignment: .leading, spacing: 14) {
            Text("MCP Client Configuration")
                .font(.system(size: 20, weight: .light))
            Text("Add this block to your MCP client configuration (Claude Code, Claude Desktop, Antigravity, or Cursor):")
                .font(.system(size: 13))
                .foregroundStyle(.secondary)

            ScrollView {
                Text(snippet)
                    .font(.system(.caption, design: .monospaced))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(16)
            }
            .background(palette.surfaceElevated, in: RoundedRectangle(cornerRadius: 20, style: .continuous))

            HStack {
                Button {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(snippet, forType: .string)
                } label: {
                    Label("Copy JSON", systemImage: "doc.on.doc")
                }
                .buttonStyle(.geminiPrimary)
                Spacer()
                Button("Close") { showMCPSheet = false }
                    .buttonStyle(.geminiTonal)
                    .keyboardShortcut(.cancelAction)
            }
        }
        .padding(24)
        .frame(width: 520, height: 360)
    }

    private var webTaskApproverCard: some View {
        let palette = GeminiPalette(scheme: colorScheme)
        let snap = store.stats?.webTaskApprovals ?? store.health?.webTaskApprovals
        let isOnline = store.isGatewayOnline
        let enabled = store.runtimeConfig?.webTaskApprovalsEnabled
            ?? snap?.enabled
            ?? store.health?.webTaskApprovalsEnabled
            ?? false
        let watcherRunning = store.runtimeConfig?.taskApprovalWatcherRunning
            ?? snap?.watcherRunning
            ?? store.health?.taskApprovalWatcherRunning
            ?? false
        let preferConv = store.runtimeConfig?.taskPreferConversationAllow
            ?? snap?.preferConversationAllow
            ?? store.health?.taskPreferConversationAllow
            ?? true

        let badgeLabel: String = {
            if !isOnline { return "Gateway Offline" }
            if enabled && watcherRunning { return "Watching" }
            if enabled { return "Enabled (Idle)" }
            return "Paused"
        }()
        let tone: StatusTone = {
            if !isOnline { return .neutral }
            if snap?.lastError != nil { return .warning }
            return (enabled && watcherRunning) ? .positive : .neutral
        }()

        return SectionCard(
            title: "Web Conversation Auto-Approver",
            subtitle: "Auto-approves browser/sandbox Task confirmation cards on gemini.google.com while isolating Mac-attached chats.",
            trailing: {
                StatusBadge(text: badgeLabel, tone: tone)
            }
        ) {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 14) {
                    infoTile("Hosted In", "API Gateway", palette: palette)
                    infoTile("Active Web Tasks", snap.map { "\($0.activeTasks)" } ?? "—", palette: palette)
                    infoTile("Approved (Session)", snap.map { "\($0.approvedTotal)" } ?? "—", palette: palette)
                    if let lastScan = snap?.lastScanAt {
                        infoTile("Last Scan", Formatters.clockTime(lastScan), palette: palette)
                    }
                    if let lastErr = snap?.lastError, !lastErr.isEmpty {
                        infoTile("Last Error", lastErr, palette: palette)
                    }
                }

                if let recent = snap?.recentApprovals, !recent.isEmpty {
                    HStack(spacing: 8) {
                        Text("Recent:")
                            .font(.system(size: 12))
                            .foregroundStyle(palette.textTertiary)
                        ForEach(recent.prefix(4)) { item in
                            StatusBadge(text: item.chatId, tone: .positive)
                        }
                    }
                }

                HStack(spacing: 20) {
                    Toggle(
                        "Enable Web Task Auto-Approval",
                        isOn: Binding(
                            get: { enabled },
                            set: { newValue in
                                Task {
                                    await store.updateGatewayConfig(
                                        GatewayConfigPatch(webTaskApprovalsEnabled: newValue)
                                    )
                                }
                            }
                        )
                    )
                    .disabled(!isOnline || store.isSavingConfig)

                    Toggle(
                        "Prefer \"Allow in this conversation\"",
                        isOn: Binding(
                            get: { preferConv },
                            set: { newValue in
                                Task {
                                    await store.updateGatewayConfig(
                                        GatewayConfigPatch(taskPreferConversationAllow: newValue)
                                    )
                                }
                            }
                        )
                    )
                    .disabled(!isOnline || store.isSavingConfig)

                    Spacer()
                }
                .font(.system(size: 13.5))
            }
        }
    }

    private func infoTile(_ label: String, _ value: String, palette: GeminiPalette) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(palette.textTertiary)
            Text(value)
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(palette.textPrimary)
                .lineLimit(1)
                .truncationMode(.middle)
                .textSelection(.enabled)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(palette.surfaceElevated, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private func badgeText(_ state: ModuleInstallState) -> String {
        switch state {
        case .running: return "Running"
        case .stopped: return "Stopped"
        case .configured: return "Ready (stdio)"
        case .notInstalled: return "Not Installed"
        }
    }

    private func badgeTone(_ state: ModuleInstallState) -> StatusTone {
        switch state {
        case .running: return .positive
        case .configured: return .accent
        case .stopped: return .warning
        case .notInstalled: return .neutral
        }
    }
}
