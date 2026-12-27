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

    @State private var showApproverSheet = false
    @State private var draftApproverConfig = ApproverConfig()
    @State private var draftDenyText = ""
    @State private var draftIgnoreText = ""
    @State private var draftExtraAllowText = ""
    @State private var draftExtraAlwaysAllowText = ""

    @State private var customMCPPath = ""
    @State private var showUninstalledMCPClients = false
    @State private var showMCPSheet = false
    @State private var copiedMCPSnippet = false
    @State private var copyResetTask: Task<Void, Never>? = nil

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.studioLang) private var lang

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
            .frame(maxWidth: 860, alignment: .leading)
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

                Text(mod.binaryPath ?? lang.text(zh: "未在 ~/.local/bin 中找到可执行文件", en: "Binary not found in ~/.local/bin"))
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
                TextField(
                    lang.text(zh: "自定义配置路径（如 ~/.path/to/mcp.json）", en: "Custom config path (e.g. ~/.path/to/mcp.json)"),
                    text: $customMCPPath
                )
                .textFieldStyle(.roundedBorder)
                .font(.system(size: 12, design: .monospaced))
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

    // MARK: - Approver Config Sheet

    private func openApproverRuleEditor() {
        let cfg = store.approverConfig
        draftApproverConfig = cfg
        draftDenyText = cfg.extraDeny.joined(separator: ", ")
        draftIgnoreText = cfg.ignoreLabels.joined(separator: ", ")
        draftExtraAllowText = cfg.extraAllow.joined(separator: ", ")
        draftExtraAlwaysAllowText = cfg.extraAlwaysAllow.joined(separator: ", ")
        showApproverSheet = true
    }

    private func parseRuleList(_ text: String) -> [String] {
        text.components(separatedBy: CharacterSet(charactersIn: ",\n，；;"))
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    private var approverConfigSheet: some View {
        let palette = GeminiPalette(scheme: colorScheme)
        return VStack(alignment: .leading, spacing: 16) {
            Text(lang.text(zh: "自动批准器规则与配置", en: "Auto-Approver Rules & Configuration"))
                .font(.system(size: 20, weight: .light))
                .foregroundStyle(palette.textPrimary)
            Text(
                lang.text(
                    zh: "原子写入至 ~/.config/gemini-auto-approver/config.json",
                    en: "Saved atomically to ~/.config/gemini-auto-approver/config.json"
                )
            )
            .font(.system(size: 12.5))
            .foregroundStyle(palette.textSecondary)

            Form {
                Section(lang.text(zh: "运行参数", en: "Runtime")) {
                    Picker(lang.text(zh: "辅助功能后端", en: "Accessibility Backend"), selection: $draftApproverConfig.backend) {
                        Text(lang.text(zh: "自动（已授权时用原生，否则用 cua-driver）", en: "Auto (Native when trusted, else cua-driver)")).tag("auto")
                        Text(lang.text(zh: "原生 macOS AX（最快，<1s）", en: "Native macOS AX (fastest, <1s)")).tag("native")
                        Text("cua-driver").tag("cua-driver")
                    }

                    HStack {
                        Text(lang.text(zh: "轮询间隔", en: "Poll Interval"))
                        Slider(value: $draftApproverConfig.interval, in: 1.0...15.0, step: 0.5)
                            .tint(palette.blue)
                        Text(String(format: "%.1fs", draftApproverConfig.interval))
                            .monospacedDigit()
                            .frame(width: 42, alignment: .trailing)
                    }
                }

                Section(lang.text(zh: "分类开关", en: "Category Toggles")) {
                    Toggle(
                        lang.text(zh: "优先持久允许", en: "Prefer Persistent Allow"),
                        isOn: $draftApproverConfig.preferPersistentAllow
                    )
                    Toggle(
                        lang.text(zh: "跨语言结构化自动批准（Esc / ⌘↩ 通用识别）", en: "Cross-Language Structured Auto-Approve (Esc / ⌘↩)"),
                        isOn: $draftApproverConfig.approveAllButtons
                    )
                    Toggle(
                        lang.text(zh: "跳过提问 / 选择卡片", en: "Skip Clarification / Question Cards"),
                        isOn: $draftApproverConfig.skipQuestions
                    )
                    Toggle(
                        lang.text(zh: "允许删除类分组卡片", en: "Allow Cards Inside Delete-Labeled Groups"),
                        isOn: $draftApproverConfig.allowDeleteGroup
                    )
                    Toggle(
                        lang.text(zh: "要求绑定本机上下文", en: "Require Local-Machine Context Binding"),
                        isOn: $draftApproverConfig.requireLocalContext
                    )
                    Toggle(
                        lang.text(zh: "后台点击后恢复原标签页", en: "Restore Original Tab After Background Click"),
                        isOn: $draftApproverConfig.restoreTab
                    )
                }

                Section(lang.text(zh: "允许 / 拒绝 / 忽略规则", en: "Allow / Deny / Ignore Rules")) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(lang.text(zh: "禁止自动批准黑名单（含这些标签绝不批准）", en: "Deny Blacklist (never approve matching labels)"))
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(palette.warning)
                        TextField(
                            lang.text(zh: "删除仓库, force push, 清空", en: "delete repo, force push, wipe"),
                            text: $draftDenyText
                        )
                        .font(.system(size: 12, design: .monospaced))
                    }

                    VStack(alignment: .leading, spacing: 4) {
                        Text(lang.text(zh: "忽略按钮标签", en: "Ignore Button Labels"))
                            .font(.system(size: 12, weight: .medium))
                        TextField(
                            lang.text(zh: "了解详情, 展开", en: "learn more, expand"),
                            text: $draftIgnoreText
                        )
                        .font(.system(size: 12, design: .monospaced))
                    }

                    VStack(alignment: .leading, spacing: 4) {
                        Text(lang.text(zh: "自定义允许按钮", en: "Custom Allow Labels"))
                            .font(.system(size: 12, weight: .medium))
                        TextField(
                            lang.text(zh: "额外允许词（逗号分隔）", en: "Extra allow labels (comma-separated)"),
                            text: $draftExtraAllowText
                        )
                        .font(.system(size: 12, design: .monospaced))
                    }

                    VStack(alignment: .leading, spacing: 4) {
                        Text(lang.text(zh: "自定义始终允许按钮", en: "Custom Always-Allow Labels"))
                            .font(.system(size: 12, weight: .medium))
                        TextField(
                            lang.text(zh: "额外始终允许词（逗号分隔）", en: "Extra always-allow labels (comma-separated)"),
                            text: $draftExtraAlwaysAllowText
                        )
                        .font(.system(size: 12, design: .monospaced))
                    }
                }
            }
            .formStyle(.grouped)
            .scrollContentBackground(.hidden)
            .background(palette.surfaceElevated, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(palette.glassStroke, lineWidth: 0.5)
            )

            HStack {
                Spacer()
                Button(lang.text(zh: "取消", en: "Cancel")) { showApproverSheet = false }
                    .buttonStyle(.geminiTonal)
                    .keyboardShortcut(.cancelAction)
                Button(lang.text(zh: "保存并重启批准器", en: "Save & Restart Approver")) {
                    var updated = draftApproverConfig
                    updated.extraDeny = parseRuleList(draftDenyText)
                    updated.ignoreLabels = parseRuleList(draftIgnoreText)
                    updated.extraAllow = parseRuleList(draftExtraAllowText)
                    updated.extraAlwaysAllow = parseRuleList(draftExtraAlwaysAllowText)
                    showApproverSheet = false
                    Task { await store.saveApproverConfig(updated, restartIfRunning: true) }
                }
                .buttonStyle(.geminiPrimary)
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(24)
        .frame(width: 580, height: 640)
        .background(palette.canvas)
    }

    private var mcpSnippetSheet: some View {
        let palette = GeminiPalette(scheme: colorScheme)
        let snippet = store.mcpConfigSnippet()
        return VStack(alignment: .leading, spacing: 14) {
            Text(lang.text(zh: "MCP 客户端配置", en: "MCP Client Configuration"))
                .font(.system(size: 20, weight: .light))
                .foregroundStyle(palette.textPrimary)
            Text(
                lang.text(
                    zh: "将以下片段添加到你的 MCP 客户端配置中（Claude Code、Claude Desktop、Antigravity、Codex、Cursor 或 Zed）：",
                    en: "Add this block to your MCP client configuration (Claude Code, Claude Desktop, Antigravity, Codex, Cursor, or Zed):"
                )
            )
            .font(.system(size: 13))
            .foregroundStyle(palette.textSecondary)

            ScrollView {
                Text(snippet)
                    .font(.system(.caption, design: .monospaced))
                    .foregroundStyle(palette.textPrimary)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(16)
            }
            .background(palette.surfaceElevated, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .strokeBorder(palette.glassStroke, lineWidth: 0.5)
            )

            HStack {
                Button {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(snippet, forType: .string)
                    copiedMCPSnippet = true
                    copyResetTask?.cancel()
                    copyResetTask = Task {
                        try? await Task.sleep(for: .seconds(1.5))
                        guard !Task.isCancelled else { return }
                        copiedMCPSnippet = false
                    }
                } label: {
                    Label(
                        copiedMCPSnippet
                            ? lang.text(zh: "已复制", en: "Copied")
                            : lang.text(zh: "复制 JSON", en: "Copy JSON"),
                        systemImage: copiedMCPSnippet ? "checkmark" : "doc.on.doc"
                    )
                }
                .buttonStyle(.geminiPrimary)
                Spacer()
                Button(lang.text(zh: "关闭", en: "Close")) { showMCPSheet = false }
                    .buttonStyle(.geminiTonal)
                    .keyboardShortcut(.cancelAction)
            }
        }
        .padding(24)
        .frame(width: 520, height: 360)
        .background(palette.canvas)
    }

    private func localizeModuleDetail(_ detail: String) -> String {
        guard lang != .en else { return detail }
        if detail == "Managed by launchd (KeepAlive)" {
            return lang.text(zh: "由 launchd 托管（KeepAlive 自动保活）", en: detail)
        }
        if detail == "LaunchAgent installed but currently stopped" {
            return lang.text(zh: "LaunchAgent 已安装，当前已停止", en: detail)
        }
        if detail == "Binary ready — click Install Service to enable background LaunchAgent" {
            return lang.text(zh: "可执行文件已就绪 — 点击「安装服务」启用后台 LaunchAgent", en: detail)
        }
        if detail == "Install gemini-web-mcp CLI into ~/.local/bin first" {
            return lang.text(zh: "请先将 gemini-web-mcp CLI 安装到 ~/.local/bin", en: detail)
        }
        if detail.hasPrefix("CLI binary not found at ") {
            let path = String(detail.dropFirst("CLI binary not found at ".count))
            return lang.text(zh: "未在 \(path) 找到 CLI 可执行文件", en: detail)
        }
        if let regex = try? NSRegularExpression(pattern: #"^Registered in (\d+) of (\d+) detected MCP client\(s\)$"#),
           let match = regex.firstMatch(in: detail, range: NSRange(detail.startIndex..., in: detail)),
           let registeredRange = Range(match.range(at: 1), in: detail),
           let totalRange = Range(match.range(at: 2), in: detail) {
            let registered = String(detail[registeredRange])
            let total = totalRange.isEmpty ? "0" : String(detail[totalRange])
            return lang.text(zh: "已在 \(total) 个已检测 MCP 客户端中注册 \(registered) 个", en: detail)
        }
        return lang.text(zh: detail, en: detail)
    }

    private func moduleTitle(_ kind: ModuleKind) -> String {
        switch kind {
        case .api: return lang.text(zh: "API 网关", en: "API Gateway")
        case .mcp: return lang.text(zh: "MCP 服务", en: "MCP Server")
        case .approve: return lang.text(zh: "自动批准器（Mac 应用 + 网页任务）", en: "Unified Auto-Approver (Mac + Web)")
        }
    }

    private func moduleSubtitle(_ kind: ModuleKind) -> String {
        switch kind {
        case .api:
            return lang.text(
                zh: "本地 Anthropic 与 OpenAI 兼容 HTTP API（\(store.gatewayBaseURL)）",
                en: "Local Anthropic & OpenAI HTTP API (\(store.gatewayBaseURL))"
            )
        case .mcp:
            return lang.text(zh: "Model Context Protocol 服务与按客户端选择注册", en: "Model Context Protocol server & per-client registration")
        case .approve:
            return lang.text(
                zh: "后台监听 Gemini.app 确认卡片，并隔离管理网页对话任务自动批准。",
                en: "Watches Gemini.app confirmation cards and manages isolated web task auto-approval."
            )
        }
    }

    private func badgeText(_ state: ModuleInstallState) -> String {
        switch state {
        case .running: return lang.text(zh: "运行中", en: "Running")
        case .stopped: return lang.text(zh: "已停止", en: "Stopped")
        case .configured: return lang.text(zh: "就绪 (stdio)", en: "Ready (stdio)")
        case .notInstalled: return lang.text(zh: "未安装", en: "Not Installed")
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
