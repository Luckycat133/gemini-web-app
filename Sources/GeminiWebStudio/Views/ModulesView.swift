import AppKit
import GeminiWebCoreKit
import SwiftUI

struct ModulesView: View {
    @Bindable var store: AppStore
    let openScheduler: () -> Void

    @State private var showApproverSheet = false
    @State private var draftApproverConfig = ApproverConfig()
    @State private var showMCPSheet = false
    @State private var copiedMCPSnippet = false
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.studioLang) private var lang

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                GeminiPageHeader(
                    title: lang.text(zh: "模块管理", en: "Modules"),
                    subtitle: lang.text(
                        zh: "独立安装、启停或配置 API、MCP 与自动批准器，同时保护日志与配置安全。",
                        en: "Install, start, stop, or configure API, MCP, and Auto-Approver independently while keeping logs and config safe."
                    )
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

                if mod.kind == .mcp && !store.mcpClients.isEmpty {
                    HStack(spacing: 8) {
                        ForEach(store.mcpClients) { client in
                            let clientState = client.registered
                                ? lang.text(zh: "已注册", en: "Registered")
                                : (client.detected
                                    ? lang.text(zh: "已检测到", en: "Detected")
                                    : lang.text(zh: "未找到", en: "Not found"))
                            StatusBadge(
                                text: "\(client.name): \(clientState)",
                                tone: client.registered ? .positive : (client.detected ? .warning : .neutral)
                            )
                        }
                    }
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
                        Button(lang.text(zh: "注册到客户端", en: "Register in Clients")) {
                            Task { await store.performModuleAction(.mcp, action: .install) }
                        }
                        .buttonStyle(.geminiPrimary)

                        Button(lang.text(zh: "取消注册", en: "Unregister")) {
                            Task { await store.performModuleAction(.mcp, action: .uninstall) }
                        }
                        .buttonStyle(.geminiTonal)

                        Button(lang.text(zh: "升级 CLI", en: "Upgrade CLI")) {
                            Task { await store.installModuleCLI(.mcp) }
                        }
                        .buttonStyle(.geminiTonal)

                        Button(lang.text(zh: "查看 JSON 片段", en: "View JSON Snippet")) {
                            showMCPSheet = true
                        }
                        .buttonStyle(.geminiGhost)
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

                        Button(lang.text(zh: "升级 CLI", en: "Upgrade CLI")) {
                            Task { await store.installModuleCLI(mod.kind) }
                        }
                        .buttonStyle(.geminiTonal)

                        if mod.kind == .api {
                            Button(lang.text(zh: "调度设置", en: "Scheduler Settings")) {
                                openScheduler()
                            }
                            .buttonStyle(.geminiTonal)
                        } else if mod.kind == .approve {
                            Button(lang.text(zh: "配置规则", en: "Configure Rules")) {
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
        let palette = GeminiPalette(scheme: colorScheme)
        return VStack(alignment: .leading, spacing: 16) {
            Text(lang.text(zh: "Mac 自动批准器配置", en: "Mac Auto-Approver Configuration"))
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

                Toggle(
                    lang.text(zh: "优先持久允许（始终允许 / 本对话允许）", en: "Prefer Persistent Allow (Always / Conversation)"),
                    isOn: $draftApproverConfig.preferPersistentAllow
                )
                Toggle(
                    lang.text(zh: "批准所有确认按钮（多语言）", en: "Approve All Confirmation Buttons (Multilingual)"),
                    isOn: $draftApproverConfig.approveAllButtons
                )
                Toggle(
                    lang.text(zh: "跳过澄清 / 提问卡片", en: "Skip Clarification / Question Cards"),
                    isOn: $draftApproverConfig.skipQuestions
                )
                Toggle(
                    lang.text(zh: "后台点击后恢复原侧边栏标签页", en: "Restore Original Sidebar Tab After Background Click"),
                    isOn: $draftApproverConfig.restoreTab
                )
                Toggle(
                    lang.text(zh: "要求绑定本机上下文", en: "Require Local-Machine Context Binding"),
                    isOn: $draftApproverConfig.requireLocalContext
                )
                Toggle(
                    lang.text(zh: "允许删除类分组中的卡片", en: "Allow Cards Inside Delete-Labeled Groups"),
                    isOn: $draftApproverConfig.allowDeleteGroup
                )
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
                    let updated = draftApproverConfig
                    showApproverSheet = false
                    Task { await store.saveApproverConfig(updated, restartIfRunning: true) }
                }
                .buttonStyle(.geminiPrimary)
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(24)
        .frame(width: 540, height: 500)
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
                    zh: "将以下片段添加到你的 MCP 客户端配置中（Claude Code、Claude Desktop、Antigravity 或 Cursor）：",
                    en: "Add this block to your MCP client configuration (Claude Code, Claude Desktop, Antigravity, or Cursor):"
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
                    Task {
                        try? await Task.sleep(for: .seconds(1.5))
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

        return SectionCard(
            title: lang.text(zh: "网页对话自动批准器", en: "Web Conversation Auto-Approver"),
            subtitle: lang.text(
                zh: "自动批准 gemini.google.com 浏览器/沙箱任务确认卡片，同时隔离绑定到 Mac 的对话。",
                en: "Auto-approves browser/sandbox Task confirmation cards on gemini.google.com while isolating Mac-attached chats."
            ),
            trailing: {
                StatusBadge(text: badgeLabel, tone: tone)
            }
        ) {
            VStack(alignment: .leading, spacing: 12) {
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

                Divider().overlay(palette.dividerSubtle)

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
                        lang.text(zh: "优先选择“在此对话中允许”", en: "Prefer \"Allow in this conversation\""),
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
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(palette.glassStroke, lineWidth: 0.5)
        )
    }

    private func localizeModuleDetail(_ detail: String) -> String {
        guard lang.isChinese else { return detail }
        if detail == "Managed by launchd (KeepAlive)" {
            return "由 launchd 托管（KeepAlive 自动保活）"
        }
        if detail == "LaunchAgent installed but currently stopped" {
            return "LaunchAgent 已安装，当前已停止"
        }
        if detail == "Binary ready — click Install Service to enable background LaunchAgent" {
            return "可执行文件已就绪 — 点击「安装服务」启用后台 LaunchAgent"
        }
        if detail == "Install gemini-web-mcp CLI into ~/.local/bin first" {
            return "请先将 gemini-web-mcp CLI 安装到 ~/.local/bin"
        }
        if detail.hasPrefix("CLI binary not found at ") {
            let path = String(detail.dropFirst("CLI binary not found at ".count))
            return "未在 \(path) 找到 CLI 可执行文件"
        }
        if let regex = try? NSRegularExpression(pattern: #"^Registered in (\d+) of (\d+) detected MCP client\(s\)$"#),
           let match = regex.firstMatch(in: detail, range: NSRange(detail.startIndex..., in: detail)),
           let registeredRange = Range(match.range(at: 1), in: detail),
           let totalRange = Range(match.range(at: 2), in: detail) {
            return "已在 \(totalRange.isEmpty ? "0" : String(detail[totalRange])) 个已检测 MCP 客户端中注册 \(String(detail[registeredRange])) 个"
        }
        return detail
            .replacingOccurrences(of: "Managed by launchd (KeepAlive)", with: "由 launchd 托管（KeepAlive 自动保活）")
            .replacingOccurrences(of: "detected MCP client(s)", with: "个已检测 MCP 客户端")
    }

    private func moduleTitle(_ kind: ModuleKind) -> String {
        switch kind {
        case .api: return lang.text(zh: "API 网关", en: "API Gateway")
        case .mcp: return lang.text(zh: "MCP 服务", en: "MCP Server")
        case .approve: return lang.text(zh: "Mac 自动批准器", en: "Mac Auto-Approver")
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
            return lang.text(zh: "Model Context Protocol 服务与 CLI 工具", en: "Model Context Protocol server & CLI tools")
        case .approve:
            return lang.text(zh: "后台监听 Gemini.app 任务确认卡片", en: "Background confirmation card watcher for Gemini.app")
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
