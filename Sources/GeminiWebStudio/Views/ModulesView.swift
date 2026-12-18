import AppKit
import GeminiWebCoreKit
import SwiftUI

struct ModulesView: View {
    @Bindable var store: AppStore
    let openScheduler: () -> Void

    @State private var showApproverSheet = false
    @State private var draftApproverConfig = ApproverConfig()
    @State private var showMCPSheet = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("Install, uninstall, start, stop, or configure each module independently. Uninstalling a LaunchAgent removes only its service plist and preserves your logs and configuration.")
                    .font(.callout)
                    .foregroundStyle(.secondary)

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
            .padding(.horizontal, 24)
            .padding(.top, 6)
            .padding(.bottom, 28)
        }
        .sheet(isPresented: $showApproverSheet) {
            approverConfigSheet
        }
        .sheet(isPresented: $showMCPSheet) {
            mcpSnippetSheet
        }
    }

    private func moduleCard(_ mod: ModuleStatus) -> some View {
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
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 16) {
                    infoItem("Binary", mod.binaryPath ?? "Not found in ~/.local/bin")
                    if let version = mod.version, !version.isEmpty {
                        infoItem("Version", version)
                    }
                    if let pid = mod.pid {
                        infoItem("PID", "\(pid)")
                    }
                    if let label = mod.kind.launchAgentLabel {
                        infoItem("LaunchAgent", mod.serviceInstalled ? label : "Not installed")
                    }
                }

                if let detail = mod.detail, !detail.isEmpty {
                    Text(detail)
                        .font(.caption)
                        .foregroundStyle(.secondary)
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

                Divider()

                HStack(spacing: 8) {
                    if isBusy {
                        ProgressView().controlSize(.small)
                        Text("Applying action…")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else if mod.kind == .mcp {
                        Button("Register in Clients") {
                            Task { await store.performModuleAction(.mcp, action: .install) }
                        }
                        .buttonStyle(.geminiPrimary)
                        .disabled(!mod.binaryInstalled)

                        Button("Unregister") {
                            Task { await store.performModuleAction(.mcp, action: .uninstall) }
                        }
                        .buttonStyle(.geminiTonal)

                        Button("View JSON Snippet") {
                            showMCPSheet = true
                        }
                        .buttonStyle(.geminiTonal)
                    } else {
                        if !mod.serviceInstalled {
                            Button("Install Service") {
                                Task { await store.performModuleAction(mod.kind, action: .install) }
                            }
                            .buttonStyle(.geminiPrimary)
                            .disabled(!mod.binaryInstalled)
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
                                .disabled(!mod.binaryInstalled)
                            }

                            Button("Uninstall Service", role: .destructive) {
                                Task { await store.performModuleAction(mod.kind, action: .uninstall) }
                            }
                            .buttonStyle(.geminiDestructive)
                        }

                        Spacer()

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
                .font(.title3.weight(.semibold))
            Text("Saved atomically to ~/.config/gemini-auto-approver/config.json")
                .font(.caption)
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
        .padding(20)
        .frame(width: 520, height: 470)
    }

    private var mcpSnippetSheet: some View {
        let snippet = store.mcpConfigSnippet()
        return VStack(alignment: .leading, spacing: 14) {
            Text("MCP Client Configuration")
                .font(.title3.weight(.semibold))
            Text("Add this block to your MCP client configuration (Claude Code, Claude Desktop, Antigravity, or Cursor):")
                .font(.caption)
                .foregroundStyle(.secondary)

            ScrollView {
                Text(snippet)
                    .font(.system(.caption, design: .monospaced))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
            }
            .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 14, style: .continuous))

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
                    .keyboardShortcut(.cancelAction)
            }
        }
        .padding(20)
        .frame(width: 520, height: 340)
    }

    private var webTaskApproverCard: some View {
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
            subtitle: "Auto-approves browser/sandbox Task confirmation cards on gemini.google.com while isolating Mac-attached chats",
            trailing: {
                StatusBadge(text: badgeLabel, tone: tone)
            }
        ) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 16) {
                    infoItem("Hosted In", "API Gateway (\(store.gatewayBaseURL))")
                    infoItem("Active Web Tasks", snap.map { "\($0.activeTasks)" } ?? "—")
                    infoItem("Approved (Session)", snap.map { "\($0.approvedTotal)" } ?? "—")
                    if let lastScan = snap?.lastScanAt {
                        infoItem("Last Scan", Formatters.clockTime(lastScan))
                    }
                    if let lastErr = snap?.lastError, !lastErr.isEmpty {
                        infoItem("Last Error", lastErr)
                    }
                }

                if let recent = snap?.recentApprovals, !recent.isEmpty {
                    HStack(spacing: 6) {
                        Text("Recent:")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        ForEach(recent.prefix(4)) { item in
                            StatusBadge(text: item.chatId, tone: .positive)
                        }
                    }
                }

                Divider()

                HStack(spacing: 18) {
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
                .font(.callout)
            }
        }
    }

    private func infoItem(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(.caption2)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.caption.weight(.medium))
                .lineLimit(1)
                .truncationMode(.middle)
                .textSelection(.enabled)
        }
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
