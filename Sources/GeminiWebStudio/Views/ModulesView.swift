import AppKit
import GeminiWebCoreKit
import SwiftUI

private let mcpRegisteredDetailRegex = try? NSRegularExpression(
    pattern: #"^Registered in (\d+) of (\d+) detected MCP client\(s\)$"#
)

struct ModulesView: View {
    @Bindable var store: AppStore
    let scope: ModuleKind
    let openScheduler: () -> Void
    var openRequests: (() -> Void)? = nil

    @State private var customMCPPath = ""
    @State private var showUninstalledMCPClients = false
    @State private var showMCPSheet = false
    @State private var copiedMCPSnippet = false
    @State private var copyResetTask: Task<Void, Never>? = nil
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.studioLang) private var lang

    var body: some View {
        let status = store.modules.first { $0.kind == scope }
            ?? ModuleStatus(kind: scope, binaryPath: nil, binaryInstalled: false, serviceInstalled: false, state: .notInstalled)
        ScrollView {
            moduleCard(status)
                .frame(maxWidth: 960, alignment: .leading).frame(maxWidth: .infinity)
                .padding(.horizontal, 28).padding(.top, 4).padding(.bottom, 32)
        }
        .sheet(isPresented: $showMCPSheet) { mcpSnippetSheet }
        .onDisappear { copyResetTask?.cancel(); copyResetTask = nil }
    }

    private func moduleCard(_ mod: ModuleStatus) -> some View {
        let palette = GeminiPalette(scheme: colorScheme)
        let isBusy = store.mutatingModules.contains(mod.kind)
        return SectionCard(
            title: moduleTitle(mod.kind), subtitle: moduleSubtitle(mod.kind),
            trailing: { StatusBadge(text: badgeText(mod.state), tone: badgeTone(mod.state)) }
        ) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 8) {
                    if let v = mod.version, !v.isEmpty { Text(lang.text(zh: "版本 \(v)", en: "Version \(v)")) }
                    if let pid = mod.pid { Text("PID \(pid)").monospacedDigit() }
                    if let label = mod.kind.launchAgentLabel {
                        Text(mod.serviceInstalled ? label : lang.text(zh: "LaunchAgent 未安装", en: "LaunchAgent not installed"))
                    }
                }.font(.system(size: 12)).foregroundStyle(palette.textSecondary)

                Text(mod.binaryPath.map { ($0 as NSString).abbreviatingWithTildeInPath } ?? lang.text(zh: "未在 ~/.local/bin 中找到可执行文件", en: "Binary not found in ~/.local/bin"))
                    .font(.system(size: 11.5, design: .monospaced)).foregroundStyle(palette.textTertiary)
                    .lineLimit(1).truncationMode(.middle).textSelection(.enabled)

                if let detail = mod.detail, !detail.isEmpty {
                    Text(localizeModuleDetail(detail)).font(.system(size: 12.5)).foregroundStyle(palette.textSecondary)
                }
                if mod.kind == .mcp { mcpSelectiveClientsSection(palette: palette, isBusy: isBusy) }

                Divider().overlay(palette.dividerSubtle)
                moduleActionRow(mod: mod, isBusy: isBusy, palette: palette)
            }
        }
    }

    private func moduleActionRow(mod: ModuleStatus, isBusy: Bool, palette: GeminiPalette) -> some View {
        HStack(spacing: 10) {
            if isBusy {
                ProgressView().controlSize(.small)
                Text(lang.text(zh: "正在执行操作…", en: "Applying action…")).font(.system(size: 12.5)).foregroundStyle(palette.textSecondary)
            } else if !mod.binaryInstalled {
                Button { Task { await store.installModuleCLI(mod.kind) } } label: {
                    Label(lang.text(zh: "安装 \(moduleTitle(mod.kind)) CLI", en: "Install \(moduleTitle(mod.kind)) CLI"), systemImage: "arrow.down.circle")
                }.buttonStyle(.geminiPrimary)
                if mod.kind == .mcp {
                    Button(lang.text(zh: "查看 JSON 片段", en: "View JSON Snippet")) { showMCPSheet = true }.buttonStyle(.geminiGhost)
                }
            } else if mod.kind == .mcp {
                Button(lang.text(zh: "查看 JSON 片段", en: "View JSON Snippet")) { showMCPSheet = true }.buttonStyle(.geminiTonal)
            } else {
                if !mod.serviceInstalled {
                    Button(lang.text(zh: "安装服务", en: "Install Service")) { Task { await store.performModuleAction(mod.kind, action: .install) } }.buttonStyle(.geminiPrimary)
                } else {
                    if mod.state == .running {
                        Button(lang.text(zh: "重启", en: "Restart")) { Task { await store.performModuleAction(mod.kind, action: .restart) } }.buttonStyle(.geminiPrimary)
                        Button(lang.text(zh: "停止", en: "Stop")) { Task { await store.performModuleAction(mod.kind, action: .stop) } }.buttonStyle(.geminiTonal)
                    } else {
                        Button(lang.text(zh: "启动", en: "Start")) { Task { await store.performModuleAction(mod.kind, action: .start) } }.buttonStyle(.geminiPrimary)
                    }
                    Button(lang.text(zh: "卸载", en: "Uninstall"), role: .destructive) { Task { await store.performModuleAction(mod.kind, action: .uninstall) } }.buttonStyle(.geminiDestructive)
                }
                Spacer()
                if let openRequests { Button(lang.text(zh: "请求记录", en: "Requests"), action: openRequests).buttonStyle(.geminiTonal) }
                Button(lang.text(zh: "调度设置", en: "Scheduler Settings"), action: openScheduler).buttonStyle(.geminiTonal)
            }
        }
    }

    private func mcpSelectiveClientsSection(palette: GeminiPalette, isBusy: Bool) -> some View {
        let active = store.mcpClients.filter { $0.detected || $0.registered }
        let others = store.mcpClients.filter { !$0.detected && !$0.registered }
        return VStack(alignment: .leading, spacing: 10) {
            Divider().overlay(palette.dividerSubtle)
            Text(lang.text(zh: "按客户端选择注册 gemini-web-mcp", en: "Select Clients for gemini-web-mcp"))
                .font(.system(size: 12.5, weight: .semibold)).foregroundStyle(palette.textPrimary)

            if store.mcpClients.isEmpty {
                Text(lang.text(zh: "未检测到客户端配置文件", en: "No MCP client configurations detected")).font(.system(size: 12)).foregroundStyle(palette.textTertiary)
            } else {
                VStack(spacing: 6) { ForEach(active) { mcpClientRow(client: $0, palette: palette, isBusy: isBusy) } }
                if !others.isEmpty {
                    DisclosureGroup(isExpanded: $showUninstalledMCPClients) {
                        VStack(spacing: 6) { ForEach(others) { mcpClientRow(client: $0, palette: palette, isBusy: isBusy) } }.padding(.top, 4)
                    } label: {
                        Text(lang.text(zh: "其他未检测客户端 (\(others.count))", en: "Other undetected clients (\(others.count))"))
                            .font(.system(size: 12, weight: .medium)).foregroundStyle(palette.textTertiary)
                    }
                }
            }

            HStack(spacing: 8) {
                StudioTextField(placeholder: lang.text(zh: "自定义配置路径（如 ~/.path/to/mcp.json）", en: "Custom config path (e.g. ~/.path/to/mcp.json)"), text: $customMCPPath, monospaced: true).disabled(isBusy)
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
                    Text(client.name).font(.system(size: 13, weight: .medium)).foregroundStyle(palette.textPrimary)
                    Text(client.format.uppercased()).font(.system(size: 10.5, design: .monospaced)).foregroundStyle(palette.textTertiary)
                    InlineStatusDot(
                        text: client.registered ? lang.text(zh: "已注册", en: "Registered") : (client.detected ? lang.text(zh: "已检测", en: "Detected") : lang.text(zh: "未找到", en: "Not Found")),
                        tone: client.registered ? .positive : (client.detected ? .warning : .neutral)
                    )
                }
                Text((client.configPath as NSString).abbreviatingWithTildeInPath).font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(palette.textTertiary).lineLimit(1).truncationMode(.middle)
            }
            Spacer()
            Toggle("", isOn: Binding(get: { client.registered }, set: { _ in Task { await store.toggleMCPClient(client) } }))
                .labelsHidden().toggleStyle(.switch).controlSize(.small).disabled(isBusy)
        }.padding(.vertical, 3)
    }

    private var mcpSnippetSheet: some View {
        let palette = GeminiPalette(scheme: colorScheme)
        let snippet = store.mcpConfigSnippet()
        return VStack(alignment: .leading, spacing: 14) {
            Text(lang.text(zh: "MCP 客户端配置", en: "MCP Client Configuration")).font(.system(size: 20, weight: .light)).foregroundStyle(palette.textPrimary)
            Text(lang.text(zh: "将以下片段添加到你的 MCP 客户端配置中（Claude Code、Claude Desktop、Antigravity、Codex、Cursor 或 Zed）：", en: "Add this block to your MCP client configuration (Claude Code, Claude Desktop, Antigravity, Codex, Cursor, or Zed):"))
                .font(.system(size: 13)).foregroundStyle(palette.textSecondary)
            StudioCodeBox(text: snippet, maxHeight: 220)
            HStack {
                Button {
                    NSPasteboard.copyString(snippet)
                    copiedMCPSnippet = true
                    copyResetTask?.cancel()
                    copyResetTask = Task {
                        try? await Task.sleep(for: .seconds(1.5))
                        if !Task.isCancelled { copiedMCPSnippet = false }
                    }
                } label: {
                    Label(copiedMCPSnippet ? lang.text(zh: "已复制", en: "Copied") : lang.text(zh: "复制 JSON", en: "Copy JSON"), systemImage: copiedMCPSnippet ? "checkmark" : "doc.on.doc")
                }.buttonStyle(.geminiPrimary)
                Spacer()
                Button(lang.text(zh: "关闭", en: "Close")) { showMCPSheet = false }.buttonStyle(.geminiTonal).keyboardShortcut(.cancelAction)
            }
        }
        .padding(24).frame(width: 520, height: 360).background(palette.canvas)
    }

    private func localizeModuleDetail(_ detail: String) -> String {
        guard lang != .en else { return detail }
        switch detail {
        case "Managed by launchd (KeepAlive)": return lang.text(zh: "由 launchd 托管（KeepAlive 自动保活）", en: detail)
        case "LaunchAgent installed but currently stopped": return lang.text(zh: "LaunchAgent 已安装，当前已停止", en: detail)
        case "Binary ready — click Install Service to enable background LaunchAgent": return lang.text(zh: "可执行文件已就绪 — 点击「安装服务」启用后台 LaunchAgent", en: detail)
        case "Install gemini-web-mcp CLI into ~/.local/bin first": return lang.text(zh: "请先将 gemini-web-mcp CLI 安装到 ~/.local/bin", en: detail)
        default: break
        }
        if detail.hasPrefix("CLI binary not found at ") {
            let path = String(detail.dropFirst("CLI binary not found at ".count))
            return lang.text(zh: "未在 \(path) 找到 CLI 可执行文件", en: detail)
        }
        if let regex = mcpRegisteredDetailRegex,
           let m = regex.firstMatch(in: detail, range: NSRange(detail.startIndex..., in: detail)),
           let r1 = Range(m.range(at: 1), in: detail), let r2 = Range(m.range(at: 2), in: detail) {
            return lang.text(zh: "已在 \(r2.isEmpty ? "0" : String(detail[r2])) 个已检测 MCP 客户端中注册 \(detail[r1]) 个", en: detail)
        }
        return lang.text(zh: detail, en: detail)
    }

    private func moduleTitle(_ kind: ModuleKind) -> String {
        switch kind {
        case .api: lang.text(zh: "API 网关", en: "API Gateway")
        case .mcp: lang.text(zh: "MCP 服务", en: "MCP Server")
        case .approve: lang.text(zh: "自动批准器（Mac 应用 + 网页任务）", en: "Unified Auto-Approver (Mac + Web)")
        }
    }

    private func moduleSubtitle(_ kind: ModuleKind) -> String {
        switch kind {
        case .api: lang.text(zh: "本地 Anthropic 与 OpenAI 兼容 HTTP API（\(store.gatewayBaseURL)）", en: "Local Anthropic & OpenAI HTTP API (\(store.gatewayBaseURL))")
        case .mcp: lang.text(zh: "Model Context Protocol 服务与按客户端选择注册", en: "Model Context Protocol server & per-client registration")
        case .approve: lang.text(zh: "后台监听 Gemini.app 确认卡片，并隔离管理网页对话任务自动批准。", en: "Watches Gemini.app confirmation cards and manages isolated web task auto-approval.")
        }
    }

    private func badgeText(_ state: ModuleInstallState) -> String {
        switch state {
        case .running: lang.text(zh: "运行中", en: "Running")
        case .stopped: lang.text(zh: "已停止", en: "Stopped")
        case .configured: lang.text(zh: "就绪 (stdio)", en: "Ready (stdio)")
        case .notInstalled: lang.text(zh: "未安装", en: "Not Installed")
        }
    }

    private func badgeTone(_ state: ModuleInstallState) -> StatusTone {
        switch state {
        case .running: .positive
        case .configured: .accent
        case .stopped: .warning
        case .notInstalled: .neutral
        }
    }
}
