import AppKit
import GeminiWebCoreKit
import SwiftUI

struct ConnectView: View {
    @Bindable var store: AppStore
    let openModules: () -> Void

    @State private var copiedKey: String?
    @State private var copyResetTask: Task<Void, Never>?
    @State private var expandedClient: ConnectClientID?

    // LAN sharing draft state (explicit apply)
    @State private var draftLANEnabled: Bool = false
    @State private var draftRequireAPIKey: Bool = false
    @State private var draftLANKey: String = ""
    @State private var didSyncLANDraft: Bool = false

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.studioLang) private var lang

    var body: some View {
        let palette = GeminiPalette(scheme: colorScheme)
        let summary = store.connectEndpointSummary

        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                GeminiPageHeader(
                    title: lang.text(zh: "接入应用", en: "Connect Apps"),
                    subtitle: lang.text(
                        zh: "复制本机接口参数、配置局域网共享，或一键接入 Codex、Claude Code、OpenCode、Zed 与 Cline。",
                        en: "Copy gateway endpoints, configure LAN sharing, or connect Codex, Claude Code, OpenCode, Zed, and Cline."
                    )
                )

                endpointsCard(summary: summary, palette: palette)
                lanSharingCard(palette: palette)
                clientsCard(palette: palette)
                genericClientCard(palette: palette)
            }
            .padding(.horizontal, 28)
            .padding(.top, 8)
            .padding(.bottom, 28)
        }
        .task {
            await store.refreshClientConnections()
            syncLANDraftFromStore(force: !didSyncLANDraft)
        }
        .onChange(of: store.selectedConnectModel) { _, _ in
            Task { await store.refreshClientConnections() }
        }
        .onChange(of: store.gatewayBaseURL) { _, _ in
            Task { await store.refreshClientConnections() }
        }
        .onChange(of: store.apiKey) { _, _ in
            Task { await store.refreshClientConnections() }
            if !didSyncLANDraft || draftLANKey.isEmpty {
                draftLANKey = store.apiKey
            }
        }
        .onChange(of: store.lanSharingEnabled) { _, newValue in
            if !didSyncLANDraft {
                draftLANEnabled = newValue
                didSyncLANDraft = true
            }
        }
    }

    private func syncLANDraftFromStore(force: Bool = false) {
        guard force || !didSyncLANDraft else { return }
        draftLANEnabled = store.lanSharingEnabled
        let currentKey = store.apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        draftLANKey = currentKey
        draftRequireAPIKey = !currentKey.isEmpty
        didSyncLANDraft = true
    }

    // MARK: - Card 1: Endpoints & Default Model

    private func endpointsCard(summary: GatewayEndpointSummary, palette: GeminiPalette) -> some View {
        SectionCard(
            title: lang.text(zh: "接口参数与默认模型", en: "Endpoints & Default Model"),
            trailing: {
                StatusBadge(
                    text: store.isGatewayOnline
                        ? lang.text(zh: "网关在线", en: "Online")
                        : lang.text(zh: "网关离线", en: "Gateway Offline"),
                    tone: store.isGatewayOnline ? .positive : .warning
                )
            }
        ) {
            VStack(alignment: .leading, spacing: 10) {
                compactCopyRow(
                    id: "openai-base",
                    label: "OpenAI / Responses",
                    value: summary.openAIBaseURL,
                    palette: palette
                )
                compactCopyRow(
                    id: "anthropic-base",
                    label: "Anthropic",
                    value: summary.anthropicBaseURL,
                    palette: palette
                )
                compactCopyRow(
                    id: "api-key",
                    label: "API Key",
                    value: summary.apiKeyPlaceholder,
                    palette: palette
                )

                Divider().overlay(palette.dividerSubtle).padding(.vertical, 2)

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(summary.models, id: \.self) { model in
                            let selected = store.effectiveConnectModel == model
                            Button {
                                store.selectedConnectModel = model
                            } label: {
                                Text(model)
                                    .font(.system(size: 11.5, weight: selected ? .semibold : .regular, design: .monospaced))
                                    .foregroundStyle(selected ? palette.onPrimary : palette.textPrimary)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 5)
                                    .background(
                                        selected ? palette.primaryFill : palette.surfaceChip,
                                        in: Capsule()
                                    )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                HStack(spacing: 8) {
                    Text(lang.text(zh: "测试命令", en: "Test curl"))
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(palette.textSecondary)

                    curlCopyButton(
                        id: "curl-responses",
                        title: "/v1/responses",
                        command: store.curlResponsesTestCommand(),
                        palette: palette
                    )
                    curlCopyButton(
                        id: "curl-chat",
                        title: "/v1/chat/completions",
                        command: buildCurlChatCommand(summary: summary),
                        palette: palette
                    )
                    curlCopyButton(
                        id: "curl-messages",
                        title: "/v1/messages",
                        command: buildCurlMessagesCommand(summary: summary),
                        palette: palette
                    )

                    Spacer()
                }
            }
        }
    }

    private func curlCopyButton(id: String, title: String, command: String, palette: GeminiPalette) -> some View {
        let isCopied = copiedKey == id
        return Button {
            copyToClipboard(command, key: id)
        } label: {
            Label(
                isCopied ? lang.text(zh: "已复制", en: "Copied") : title,
                systemImage: isCopied ? "checkmark" : "terminal"
            )
            .font(.system(size: 11, weight: .medium, design: .monospaced))
        }
        .buttonStyle(.geminiTonalCompact)
    }

    private func buildCurlChatCommand(summary: GatewayEndpointSummary) -> String {
        let key = store.apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        let authLine = key.isEmpty ? "" : "  -H \"Authorization: Bearer \(key)\" \\\n"
        return """
        curl -sS \(summary.openAIBaseURL)/chat/completions \\
          -H "Content-Type: application/json" \\
        \(authLine)  -d '{
            "model": "\(store.effectiveConnectModel)",
            "messages": [{"role": "user", "content": "ping"}]
          }'
        """
    }

    private func buildCurlMessagesCommand(summary: GatewayEndpointSummary) -> String {
        let key = store.apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        let authHeader = key.isEmpty ? "" : "  -H \"x-api-key: \(key)\" \\\n"
        return """
        curl -sS \(summary.anthropicBaseURL)/messages \\
          -H "Content-Type: application/json" \\
          -H "anthropic-version: 2023-06-01" \\
        \(authHeader)  -d '{
            "model": "\(store.effectiveConnectModel)",
            "max_tokens": 128,
            "messages": [{"role": "user", "content": "ping"}]
          }'
        """
    }

    // MARK: - Card 2: LAN Sharing & Remote Sync

    private func lanSharingCard(palette: GeminiPalette) -> some View {
        SectionCard(
            title: lang.text(zh: "局域网多设备共享与远程同步", en: "LAN Multi-Device Sharing & Remote Sync"),
            subtitle: lang.text(
                zh: "仅在主机 Mac 刷新 Cookie，其他设备连本网关即可；修改共享开关或密钥后请点击「应用共享设置」。",
                en: "Refresh cookies on this host Mac only; click Apply Sharing Settings after changing toggle or key."
            ),
            trailing: {
                StatusBadge(
                    text: store.lanSharingEnabled
                        ? lang.text(zh: "共享已开启", en: "Sharing Active")
                        : lang.text(zh: "仅本机", en: "Loopback Only"),
                    tone: store.lanSharingEnabled ? .positive : .neutral
                )
            }
        ) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 12) {
                    Toggle(
                        lang.text(zh: "局域网多设备共享", en: "LAN Multi-Device Sharing"),
                        isOn: $draftLANEnabled
                    )
                    .toggleStyle(.switch)
                    .controlSize(.small)
                    .disabled(store.lanSharingBusy)
                    .font(.system(size: 13, weight: .medium))

                    Spacer()

                    if store.lanSharingEnabled != draftLANEnabled {
                        StatusBadge(
                            text: lang.text(zh: "未应用", en: "Pending"),
                            tone: .warning
                        )
                    }
                }

                Divider().overlay(palette.dividerSubtle)

                Toggle(
                    lang.text(zh: "局域网访问需要 API Key", en: "Require API Key for LAN Access"),
                    isOn: $draftRequireAPIKey
                )
                .toggleStyle(.switch)
                .controlSize(.small)
                .disabled(store.lanSharingBusy)
                .font(.system(size: 12.5, weight: .medium))

                if draftRequireAPIKey {
                    HStack(spacing: 8) {
                        TextField(
                            lang.text(zh: "输入自定义 API Key", en: "Enter custom API Key"),
                            text: $draftLANKey
                        )
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 12, design: .monospaced))
                        .disabled(store.lanSharingBusy)

                        Button {
                            draftLANKey = LANSharingService.generateRandomKey()
                        } label: {
                            Label(lang.text(zh: "随机生成", en: "Generate"), systemImage: "dice")
                        }
                        .buttonStyle(.geminiTonalCompact)
                        .disabled(store.lanSharingBusy)

                        Button {
                            copyToClipboard(draftLANKey, key: "lan-draft-key")
                        } label: {
                            Image(systemName: copiedKey == "lan-draft-key" ? "checkmark" : "doc.on.doc")
                                .font(.system(size: 11.5, weight: .medium))
                                .foregroundStyle(copiedKey == "lan-draft-key" ? palette.positive : palette.textSecondary)
                                .frame(width: 26, height: 24)
                                .background(palette.surfaceChip, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                        }
                        .buttonStyle(.plain)
                        .disabled(draftLANKey.isEmpty)
                        .help(lang.text(zh: "复制密钥", en: "Copy Key"))
                    }
                } else {
                    Text(
                        lang.text(
                            zh: "已关闭密钥校验（仅建议在受信任家庭/办公局域网使用，本机与局域网客户端均可免密直连）",
                            en: "API key check disabled (recommended only for trusted home/office LANs; local and LAN clients connect without key)."
                        )
                    )
                    .font(.system(size: 11.5))
                    .foregroundStyle(palette.textTertiary)
                }

                HStack(spacing: 10) {
                    Button {
                        let enabled = draftLANEnabled
                        let requireKey = draftRequireAPIKey
                        let customKey = requireKey ? draftLANKey.trimmingCharacters(in: .whitespacesAndNewlines) : nil
                        Task {
                            await store.setLANSharing(
                                enabled: enabled,
                                customAPIKey: customKey,
                                requireAPIKey: requireKey
                            )
                            syncLANDraftFromStore(force: true)
                        }
                    } label: {
                        if store.lanSharingBusy {
                            HStack(spacing: 6) {
                                ProgressView().controlSize(.small)
                                Text(lang.text(zh: "正在重载服务…", en: "Reloading LaunchAgent…"))
                            }
                        } else {
                            Label(
                                lang.text(zh: "应用共享设置", en: "Apply Sharing Settings"),
                                systemImage: "arrow.triangle.2.circlepath"
                            )
                        }
                    }
                    .buttonStyle(.geminiPrimaryCompact)
                    .disabled(store.lanSharingBusy)

                    if store.lanSharingEnabled, let lanURL = store.lanSharingURL {
                        Button {
                            copyToClipboard(lanURL, key: "lan-url")
                        } label: {
                            Label(
                                copiedKey == "lan-url" ? lang.text(zh: "已复制地址", en: "URL Copied") : lanURL,
                                systemImage: copiedKey == "lan-url" ? "checkmark" : "link"
                            )
                            .font(.system(size: 11, design: .monospaced))
                            .lineLimit(1)
                        }
                        .buttonStyle(.geminiTonalCompact)

                        Button {
                            copyToClipboard(formatRemoteSyncBundle(store.remoteSyncBundle()), key: "remote-sync-bundle")
                        } label: {
                            Label(
                                copiedKey == "remote-sync-bundle"
                                    ? lang.text(zh: "已复制同步配置", en: "Sync Bundle Copied")
                                    : lang.text(zh: "复制多设备同步配置", en: "Copy Multi-Device Sync Config"),
                                systemImage: copiedKey == "remote-sync-bundle" ? "checkmark" : "square.on.square.on.square"
                            )
                        }
                        .buttonStyle(.geminiTonalCompact)
                    }

                    Spacer()
                }
            }
        }
    }

    private func formatRemoteSyncBundle(_ bundle: RemoteSyncBundle) -> String {
        """
        # Gemini Web Gateway Remote Sync Bundle
        # Endpoint: \(bundle.targetBaseURL)
        # Model: \(bundle.model)

        ## Shell Env
        \(bundle.shellEnvExport)

        ## Codex (~/.codex/config.toml)
        \(bundle.codexConfigTOML)

        ## Claude Code (~/.claude/settings.json)
        \(bundle.claudeCodeJSON)

        ## OpenCode (~/.config/opencode/opencode.json)
        \(bundle.openCodeJSON)
        """
    }

    // MARK: - Card 3: Mainstream Clients

    private func clientsCard(palette: GeminiPalette) -> some View {
        let clientRows = store.clientConnections.filter { $0.id != .genericOpenAI }
        return SectionCard(
            title: lang.text(zh: "主流客户端接入", en: "Client Setup"),
            subtitle: lang.text(
                zh: "Codex、OpenCode 与 Zed 仅添加隔离 Provider，Claude Code 写入 env（首次修改自动备份 .bak）。",
                en: "Codex, OpenCode, and Zed add an isolated provider while Claude Code sets env (auto .bak backup on first edit)."
            ),
            trailing: {
                Button(lang.text(zh: "前往服务模块", en: "Open Modules"), action: openModules)
                    .buttonStyle(.geminiGhost)
            }
        ) {
            VStack(spacing: 0) {
                ForEach(Array(clientRows.enumerated()), id: \.element.id) { index, client in
                    if index > 0 {
                        Divider().overlay(palette.dividerSubtle).padding(.vertical, 10)
                    }
                    clientRow(client: client, palette: palette)
                }
            }
        }
    }

    private func clientRow(client: ConnectClientStatus, palette: GeminiPalette) -> some View {
        let isBusy = store.mutatingConnectClients.contains(client.id)
        let isExpanded = expandedClient == client.id

        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .center, spacing: 10) {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 8) {
                        Text(client.name)
                            .font(.system(size: 13.5, weight: .semibold))
                            .foregroundStyle(palette.textPrimary)
                            .lineLimit(1)

                        if client.supportsOneClick {
                            StatusBadge(
                                text: client.isConfigured
                                    ? (client.matchesCurrentGateway
                                        ? lang.text(zh: "已配置", en: "Configured")
                                        : lang.text(zh: "需同步地址", en: "URL Mismatch"))
                                    : lang.text(zh: "未配置", en: "Not Configured"),
                                tone: client.isConfigured
                                    ? (client.matchesCurrentGateway ? .positive : .warning)
                                    : .neutral
                            )
                        }

                        if client.id == .codex && client.isActiveDefault {
                            StatusBadge(
                                text: lang.text(zh: "默认已指向 Gemini", en: "Default: Gemini"),
                                tone: .accent
                            )
                        }
                    }

                    Text(client.configPath.map { ($0 as NSString).abbreviatingWithTildeInPath } ?? client.snippetTitle)
                        .font(.system(size: 11.5, design: .monospaced))
                        .foregroundStyle(palette.textTertiary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }

                Spacer(minLength: 12)

                if isBusy {
                    ProgressView().controlSize(.small)
                } else {
                    HStack(spacing: 6) {
                        if client.supportsOneClick {
                            Button {
                                Task { await store.configureClient(client.id) }
                            } label: {
                                Text(
                                    client.isConfigured
                                        ? lang.text(zh: "更新", en: "Update")
                                        : lang.text(zh: "一键配置", en: "One-Click Configure")
                                )
                                .lineLimit(1)
                            }
                            .buttonStyle(.geminiPrimaryCompact)
                            .fixedSize(horizontal: true, vertical: false)

                            if client.isConfigured {
                                Button {
                                    Task { await store.removeClientConfig(client.id) }
                                } label: {
                                    Image(systemName: "trash")
                                        .font(.system(size: 11.5))
                                        .foregroundStyle(palette.textSecondary)
                                        .frame(width: 28, height: 26)
                                        .background(palette.surfaceChip, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                                }
                                .buttonStyle(.plain)
                                .help(lang.text(zh: "移除配置", en: "Remove"))
                            }
                        } else {
                            Button {
                                copyToClipboard(client.snippet, key: "copy-\(client.id.rawValue)")
                            } label: {
                                Label(
                                    copiedKey == "copy-\(client.id.rawValue)"
                                        ? lang.text(zh: "已复制", en: "Copied")
                                        : lang.text(zh: "复制", en: "Copy"),
                                    systemImage: copiedKey == "copy-\(client.id.rawValue)" ? "checkmark" : "doc.on.doc"
                                )
                                .lineLimit(1)
                            }
                            .buttonStyle(.geminiPrimaryCompact)
                            .fixedSize(horizontal: true, vertical: false)
                        }
                    }
                }
            }

            if client.id == .codex {
                Text(
                    lang.text(
                        zh: "已同步 ~/.codex/gemini-web-models.json；设为默认后重启 Codex 即可在模型列表看到全部 Gemini 4 模型，随时可一键恢复 OpenAI。",
                        en: "Synced ~/.codex/gemini-web-models.json; restart Codex after setting default to see all Gemini 4 models, or restore OpenAI anytime."
                    )
                )
                .font(.system(size: 11.5))
                .foregroundStyle(palette.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            }

            if !isBusy {
                HStack(spacing: 8) {
                    if client.id == .codex && client.supportsOneClick {
                        Button {
                            let targetDefault = !client.isActiveDefault
                            Task { await store.setCodexDefaultProvider(enabled: targetDefault) }
                        } label: {
                            Text(
                                client.isActiveDefault
                                    ? lang.text(zh: "恢复 OpenAI 默认", en: "Restore OpenAI Default")
                                    : lang.text(zh: "设为默认并同步模型列表", en: "Set Default & Sync Models")
                            )
                            .lineLimit(1)
                        }
                        .buttonStyle(.geminiTonalCompact)
                        .fixedSize(horizontal: true, vertical: false)
                    }

                    if let cmd = client.launchCommand, client.supportsOneClick {
                        Button {
                            copyToClipboard(cmd, key: "cmd-\(client.id.rawValue)")
                        } label: {
                            Label(
                                copiedKey == "cmd-\(client.id.rawValue)"
                                    ? lang.text(zh: "已复制", en: "Copied")
                                    : lang.text(zh: "复制启动命令", en: "Copy Launch Cmd"),
                                systemImage: copiedKey == "cmd-\(client.id.rawValue)" ? "checkmark" : "terminal"
                            )
                            .lineLimit(1)
                        }
                        .buttonStyle(.geminiTonalCompact)
                        .fixedSize(horizontal: true, vertical: false)
                    }

                    Button {
                        withAnimation(.easeInOut(duration: 0.16)) {
                            expandedClient = isExpanded ? nil : client.id
                        }
                    } label: {
                        Text(
                            isExpanded
                                ? lang.text(zh: "收起", en: "Hide")
                                : lang.text(zh: "查看配置", en: "View Config")
                        )
                        .lineLimit(1)
                    }
                    .buttonStyle(.geminiTonalCompact)
                    .fixedSize(horizontal: true, vertical: false)

                    Spacer()
                }
            }

            if isExpanded {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text(client.snippetTitle)
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(palette.textSecondary)
                        Spacer()
                        Button {
                            copyToClipboard(client.snippet, key: "snippet-\(client.id.rawValue)")
                        } label: {
                            Label(
                                copiedKey == "snippet-\(client.id.rawValue)"
                                    ? lang.text(zh: "已复制全部", en: "Copied All")
                                    : lang.text(zh: "复制全部", en: "Copy All"),
                                systemImage: copiedKey == "snippet-\(client.id.rawValue)" ? "checkmark" : "doc.on.doc"
                            )
                        }
                        .buttonStyle(.geminiTonalCompact)
                    }

                    Text(client.snippet)
                        .font(.system(size: 11.5, design: .monospaced))
                        .foregroundStyle(palette.textPrimary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .textSelection(.enabled)
                }
                .padding(10)
                .background(palette.surfaceChip.opacity(0.65), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
        }
    }

    // MARK: - Card 4: Generic OpenAI / Anthropic Client

    private func genericClientCard(palette: GeminiPalette) -> some View {
        let generic = store.clientConnections.first(where: { $0.id == .genericOpenAI })
        let snippet = generic?.snippet ?? ""
        return SectionCard(
            title: lang.text(zh: "通用 OpenAI / Anthropic 客户端", en: "Generic OpenAI / Anthropic Clients"),
            subtitle: lang.text(
                zh: "适用于 Cherry Studio、Chatbox、Open WebUI 等支持自定义接口的任意应用",
                en: "For Cherry Studio, Chatbox, Open WebUI, or any app supporting custom endpoints."
            ),
            trailing: {
                Button {
                    copyToClipboard(snippet, key: "generic-snippet")
                } label: {
                    Label(
                        copiedKey == "generic-snippet"
                            ? lang.text(zh: "已复制", en: "Copied")
                            : lang.text(zh: "复制配置", en: "Copy Config"),
                        systemImage: copiedKey == "generic-snippet" ? "checkmark" : "doc.on.doc"
                    )
                }
                .buttonStyle(.geminiTonalCompact)
                .disabled(snippet.isEmpty)
            }
        ) {
            if snippet.isEmpty {
                Text(lang.text(zh: "正在加载配置片段…", en: "Loading configuration snippet…"))
                    .font(.system(size: 12))
                    .foregroundStyle(palette.textTertiary)
            } else {
                Text(snippet)
                    .font(.system(size: 11.5, design: .monospaced))
                    .foregroundStyle(palette.textPrimary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .textSelection(.enabled)
                    .padding(10)
                    .background(palette.surfaceChip.opacity(0.65), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
        }
    }

    // MARK: - Helpers

    private func compactCopyRow(
        id: String,
        label: String,
        value: String,
        palette: GeminiPalette
    ) -> some View {
        HStack(spacing: 12) {
            Text(label)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(palette.textSecondary)
                .frame(width: 130, alignment: .leading)
            Text(value)
                .font(.system(size: 12.5, design: .monospaced))
                .foregroundStyle(palette.textPrimary)
                .lineLimit(1)
                .truncationMode(.middle)
                .textSelection(.enabled)
            Spacer()
            Button {
                copyToClipboard(value, key: id)
            } label: {
                Image(systemName: copiedKey == id ? "checkmark" : "doc.on.doc")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(copiedKey == id ? palette.positive : palette.textSecondary)
                    .frame(width: 26, height: 24)
                    .background(palette.surfaceChip, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            }
            .buttonStyle(.plain)
            .help(lang.text(zh: "复制", en: "Copy"))
        }
        .padding(.vertical, 3)
    }

    private func copyToClipboard(_ text: String, key: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        copiedKey = key
        copyResetTask?.cancel()
        copyResetTask = Task {
            try? await Task.sleep(for: .seconds(1.6))
            guard !Task.isCancelled else { return }
            if copiedKey == key {
                copiedKey = nil
            }
        }
    }
}
