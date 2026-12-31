import AppKit
import GeminiWebCoreKit
import SwiftUI

struct ModulesView: View {
    @Bindable var store: AppStore
    var scope: ModuleKind? = nil
    var embeddedInWorkspace: Bool = false
    let openScheduler: () -> Void
    let openRequests: (() -> Void)?
    var openMCPMonitor: (() -> Void)? = nil

    init(
        store: AppStore,
        scope: ModuleKind? = nil,
        embeddedInWorkspace: Bool = false,
        openScheduler: @escaping () -> Void,
        openRequests: (() -> Void)? = nil,
        openMCPMonitor: (() -> Void)? = nil
    ) {
        self.store = store
        self.scope = scope
        self.embeddedInWorkspace = embeddedInWorkspace
        self.openScheduler = openScheduler
        self.openRequests = openRequests
        self.openMCPMonitor = openMCPMonitor
    }

    @State var showApproverSheet = false
    @State var draftApproverConfig = ApproverConfig()
    @State var draftDenyText = ""
    @State var draftIgnoreText = ""
    @State var draftExtraAllowText = ""
    @State var draftExtraAlwaysAllowText = ""

    @State private var customMCPPath = ""
    @State private var showUninstalledMCPClients = false
    @State var showMCPSheet = false
    @State var copiedMCPSnippet = false
    @State var copyResetTask: Task<Void, Never>? = nil

    @Environment(\.colorScheme) var colorScheme
    @Environment(\.studioLang) var lang

    var body: some View {
        let kinds = scope.map { [$0] } ?? ModuleKind.allCases
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if scope == nil && !embeddedInWorkspace {
                    GeminiPageHeader(
                        title: lang.text(zh: "模块", en: "Modules")
                    )
                }

                ForEach(kinds) { kind in
                    let status = store.modules.first(where: { $0.kind == kind }) ?? ModuleStatus(
                        kind: kind,
                        binaryPath: nil,
                        binaryInstalled: false,
                        serviceInstalled: false,
                        state: .notInstalled
                    )
                    moduleCard(status)
                }
            }
            .frame(maxWidth: 960, alignment: .leading)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 28)
            .padding(.top, (scope != nil || embeddedInWorkspace) ? 4 : 8)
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
            title: moduleTitle(mod.kind),
            subtitle: moduleSubtitle(mod.kind),
            trailing: {
                StatusBadge(text: badgeText(mod.state), tone: badgeTone(mod.state))
            }
        ) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 8) {
                    if let version = mod.version, !version.isEmpty {
                        Text(lang.text(zh: "版本 \(version)", en: "Version \(version)"))
                    }
                    if let pid = mod.pid {
                        Text("PID \(String(pid))")
                            .monospacedDigit()
                    }
                    if let label = mod.kind.launchAgentLabel {
                        Text(
                            mod.serviceInstalled
                                ? label
                                : lang.text(zh: "LaunchAgent 未安装", en: "LaunchAgent not installed")
                        )
                    }
                }
                .font(.system(size: 12))
                .foregroundStyle(palette.textSecondary)

                Text(mod.binaryPath.map { ($0 as NSString).abbreviatingWithTildeInPath } ?? lang.text(zh: "未在 ~/.local/bin 中找到可执行文件", en: "Binary not found in ~/.local/bin"))
                    .font(.system(size: 11.5, design: .monospaced))
                    .foregroundStyle(palette.textTertiary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .textSelection(.enabled)

                if let detail = mod.detail, !detail.isEmpty {
                    Text(localizeModuleDetail(detail))
                        .font(.system(size: 12.5))
                        .foregroundStyle(palette.textSecondary)
                }

                if mod.kind == .mcp {
                    mcpSelectiveClientsSection(palette: palette, isBusy: isBusy)
                }

                if mod.kind == .approve {
                    unifiedWebTaskApproverSubsection(palette: palette)
                }

                Divider().overlay(palette.dividerSubtle)

                HStack(spacing: 10) {
                    if isBusy {
                        ProgressView().controlSize(.small)
                        Text(lang.text(zh: "正在执行操作…", en: "Applying action…"))
                            .font(.system(size: 12.5))
                            .foregroundStyle(palette.textSecondary)
                    } else if !mod.binaryInstalled {
                        Button {
                            Task { await store.installModuleCLI(mod.kind) }
                        } label: {
                            Label(
                                lang.text(
                                    zh: "安装 \(moduleTitle(mod.kind)) CLI",
                                    en: "Install \(moduleTitle(mod.kind)) CLI"
                                ),
                                systemImage: "arrow.down.circle"
                            )
                        }
                        .buttonStyle(.geminiPrimary)

                        if mod.kind == .mcp {
                            Button(lang.text(zh: "查看 JSON 片段", en: "View JSON Snippet")) {
                                showMCPSheet = true
                            }
                            .buttonStyle(.geminiGhost)
                        }
                    } else if mod.kind == .mcp {
                        Button(lang.text(zh: "查看 JSON 片段", en: "View JSON Snippet")) {
                            showMCPSheet = true
                        }
                        .buttonStyle(.geminiTonal)
                        if scope != .mcp, let openMCPMonitor {
                            Spacer()
                            Button(lang.text(zh: "查看监控", en: "Open Monitor"), action: openMCPMonitor)
                                .buttonStyle(.geminiTonal)
                        }
                    } else {
                        if !mod.serviceInstalled {
                            Button(lang.text(zh: "安装服务", en: "Install Service")) {
                                Task { await store.performModuleAction(mod.kind, action: .install) }
                            }
                            .buttonStyle(.geminiPrimary)
                        } else {
                            if mod.state == .running {
                                Button(lang.text(zh: "重启", en: "Restart")) {
                                    Task { await store.performModuleAction(mod.kind, action: .restart) }
                                }
                                .buttonStyle(.geminiPrimary)

                                Button(lang.text(zh: "停止", en: "Stop")) {
                                    Task { await store.performModuleAction(mod.kind, action: .stop) }
                                }
                                .buttonStyle(.geminiTonal)
                            } else {
                                Button(lang.text(zh: "启动", en: "Start")) {
                                    Task { await store.performModuleAction(mod.kind, action: .start) }
                                }
                                .buttonStyle(.geminiPrimary)
                            }

                            Button(lang.text(zh: "卸载", en: "Uninstall"), role: .destructive) {
                                Task { await store.performModuleAction(mod.kind, action: .uninstall) }
                            }
                            .buttonStyle(.geminiDestructive)
                        }

                        Spacer()

                        if mod.kind == .api {
                            if let openRequests {
                                Button(lang.text(zh: "请求记录", en: "Requests"), action: openRequests)
                                    .buttonStyle(.geminiTonal)
                            }
                            Button(lang.text(zh: "调度设置", en: "Scheduler Settings"), action: openScheduler)
                                .buttonStyle(.geminiTonal)
                        } else if mod.kind == .approve {
                            Button(lang.text(zh: "配置允许/拒绝规则", en: "Configure Allow/Deny Rules")) {
                                openApproverRuleEditor()
                            }
                            .buttonStyle(.geminiTonal)
                        }
                    }
                }
            }
        }
    }

    // MARK: - MCP Selective Per-Client Switches

    private func mcpSelectiveClientsSection(palette: GeminiPalette, isBusy: Bool) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Divider().overlay(palette.dividerSubtle)

            Text(lang.text(zh: "按客户端选择注册 gemini-web-mcp", en: "Select Clients for gemini-web-mcp"))
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(palette.textPrimary)

            if store.mcpClients.isEmpty {
                Text(lang.text(zh: "未检测到客户端配置文件", en: "No MCP client configurations detected"))
                    .font(.system(size: 12))
                    .foregroundStyle(palette.textTertiary)
            } else {
                let activeClients = store.mcpClients.filter { $0.detected || $0.registered }
                let otherClients = store.mcpClients.filter { !$0.detected && !$0.registered }

                VStack(spacing: 6) {
                    ForEach(activeClients) { client in
                        mcpClientRow(client: client, palette: palette, isBusy: isBusy)
                    }
                }

                if !otherClients.isEmpty {
                    DisclosureGroup(
                        isExpanded: $showUninstalledMCPClients,
                        content: {
                            VStack(spacing: 6) {
                                ForEach(otherClients) { client in
                                    mcpClientRow(client: client, palette: palette, isBusy: isBusy)
                                }
                            }
                            .padding(.top, 4)
                        },
                        label: {
                            Text(
                                lang.text(
                                    zh: "其他未检测客户端 (\(otherClients.count))",
                                    en: "Other undetected clients (\(otherClients.count))"
                                )
                            )
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(palette.textTertiary)
                        }
                    )
                }
            }

            HStack(spacing: 8) {
                StudioTextField(
                    placeholder: lang.text(zh: "自定义配置路径（如 ~/.path/to/mcp.json）", en: "Custom config path (e.g. ~/.path/to/mcp.json)"),
                    text: $customMCPPath,
                    monospaced: true
                )
                .disabled(isBusy)

                Button(lang.text(zh: "写入", en: "Write")) {
                    let path = customMCPPath.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !path.isEmpty else { return }
                    Task {
                        await store.registerCustomMCPConfig(path: path)
                        customMCPPath = ""
                    }
                }
                .buttonStyle(.geminiTonalCompact)
                .disabled(isBusy || customMCPPath.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
    }

    private func mcpClientRow(client: MCPClientRegistration, palette: GeminiPalette, isBusy: Bool) -> some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 8) {
                    Text(client.name)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(palette.textPrimary)
                    Text(client.format.uppercased())
                        .font(.system(size: 10.5, design: .monospaced))
                        .foregroundStyle(palette.textTertiary)
                    InlineStatusDot(
                        text: client.registered
                            ? lang.text(zh: "已注册", en: "Registered")
                            : (client.detected
                                ? lang.text(zh: "已检测", en: "Detected")
                                : lang.text(zh: "未找到", en: "Not Found")),
                        tone: client.registered ? .positive : (client.detected ? .warning : .neutral)
                    )
                }
                Text((client.configPath as NSString).abbreviatingWithTildeInPath)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(palette.textTertiary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }

            Spacer()

            Toggle(
                "",
                isOn: Binding(
                    get: { client.registered },
                    set: { _ in
                        Task { await store.toggleMCPClient(client) }
                    }
                )
            )
            .labelsHidden()
            .toggleStyle(.switch)
            .controlSize(.small)
            .disabled(isBusy)
        }
        .padding(.vertical, 3)
    }

    // MARK: - Unified Auto-Approver Web Task Subsection

    private func unifiedWebTaskApproverSubsection(palette: GeminiPalette) -> some View {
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
            if !isOnline { return lang.text(zh: "网关离线", en: "Gateway Offline") }
            if enabled && watcherRunning { return lang.text(zh: "监听中", en: "Watching") }
            if enabled { return lang.text(zh: "已启用（空闲）", en: "Enabled (Idle)") }
            return lang.text(zh: "已暂停", en: "Paused")
        }()
        let tone: StatusTone = {
            if !isOnline { return .neutral }
            if snap?.lastError != nil { return .warning }
            return (enabled && watcherRunning) ? .positive : .neutral
        }()

        return VStack(alignment: .leading, spacing: 10) {
            Divider().overlay(palette.dividerSubtle)

            HStack(spacing: 8) {
                Text(lang.text(zh: "网页对话任务自动批准", en: "Web Conversation Task Auto-Approver"))
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(palette.textPrimary)
                StatusBadge(text: badgeLabel, tone: tone)
                Spacer()
            }

            HStack(spacing: 12) {
                Text(lang.text(zh: "宿主：API 网关", en: "Host: API Gateway"))
                Text("·")
                Text(lang.text(zh: "活跃任务 \(snap.map { "\($0.activeTasks)" } ?? "—")", en: "Active \(snap.map { "\($0.activeTasks)" } ?? "—")"))
                    .monospacedDigit()
                Text("·")
                Text(lang.text(zh: "本次已批准 \(snap.map { "\($0.approvedTotal)" } ?? "—")", en: "Approved \(snap.map { "\($0.approvedTotal)" } ?? "—")"))
                    .monospacedDigit()
                if let lastScan = snap?.lastScanAt {
                    Text("·")
                    Text(lang.text(zh: "上次扫描 \(Formatters.clockTime(lastScan))", en: "Last scan \(Formatters.clockTime(lastScan))"))
                }
                if let lastErr = snap?.lastError, !lastErr.isEmpty {
                    Text("·")
                    Text(localizeModuleDetail(lastErr))
                        .foregroundStyle(palette.warning)
                }
            }
            .font(.system(size: 12))
            .foregroundStyle(palette.textSecondary)

            if let recent = snap?.recentApprovals, !recent.isEmpty {
                HStack(spacing: 8) {
                    Text(lang.text(zh: "最近批准：", en: "Recent:"))
                        .font(.system(size: 12))
                        .foregroundStyle(palette.textTertiary)
                    ForEach(recent.prefix(4)) { item in
                        StatusBadge(text: item.chatId, tone: .positive)
                    }
                }
            }

            HStack(spacing: 20) {
                Toggle(
                    lang.text(zh: "启用网页任务自动批准", en: "Enable Web Task Auto-Approval"),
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
                    lang.text(zh: "优先“在此对话中允许”", en: "Prefer \"Allow in this conversation\""),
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
            .font(.system(size: 13))
        }
    }
}
