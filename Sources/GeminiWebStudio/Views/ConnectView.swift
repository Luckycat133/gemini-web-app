import AppKit
import GeminiWebCoreKit
import SwiftUI

struct ConnectView: View {
    @Bindable var store: AppStore
    let openModules: () -> Void

    @State private var copiedKey: String?
    @State private var expandedSnippets: Set<ConnectClientID> = []
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.studioLang) private var lang

    var body: some View {
        let palette = GeminiPalette(scheme: colorScheme)
        let summary = store.connectEndpointSummary
        let oneClickClients = store.clientConnections.filter(\.supportsOneClick)
        let manualClients = store.clientConnections.filter { !$0.supportsOneClick }

        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                GeminiPageHeader(
                    title: lang.text(zh: "接入应用", en: "Connect Apps"),
                    subtitle: lang.text(
                        zh: "查看本机网关接口地址与模型，并一键写入 Codex、Claude Code、OpenCode 等客户端配置（自动备份原文件）。",
                        en: "Copy local gateway endpoints and models, or one-click configure Codex, Claude Code, and OpenCode with automatic .bak backups."
                    )
                )

                endpointsCard(summary: summary, palette: palette)

                if !oneClickClients.isEmpty {
                    VStack(alignment: .leading, spacing: 14) {
                        Text(lang.text(zh: "一键自动配置", en: "One-Click Setup"))
                            .font(.system(size: 13.5, weight: .semibold))
                            .foregroundStyle(palette.textSecondary)
                            .padding(.leading, 4)

                        ForEach(oneClickClients) { client in
                            oneClickClientCard(client: client, palette: palette)
                        }
                    }
                }

                if !manualClients.isEmpty {
                    VStack(alignment: .leading, spacing: 14) {
                        Text(lang.text(zh: "其他客户端配置指南", en: "Other Clients (Manual Setup)"))
                            .font(.system(size: 13.5, weight: .semibold))
                            .foregroundStyle(palette.textSecondary)
                            .padding(.leading, 4)

                        ForEach(manualClients) { client in
                            manualClientCard(client: client, palette: palette)
                        }
                    }
                }

                mcpQuickCard(palette: palette)
            }
            .padding(.horizontal, 28)
            .padding(.top, 8)
            .padding(.bottom, 32)
        }
        .task {
            await store.refreshClientConnections()
        }
        .onChange(of: store.selectedConnectModel) { _, _ in
            Task { await store.refreshClientConnections() }
        }
        .onChange(of: store.gatewayBaseURL) { _, _ in
            Task { await store.refreshClientConnections() }
        }
    }

    private func endpointsCard(summary: GatewayEndpointSummary, palette: GeminiPalette) -> some View {
        SectionCard(
            title: lang.text(zh: "网关接口与默认模型", en: "Gateway Endpoints & Default Model"),
            subtitle: lang.text(
                zh: "同时兼容带 /v1 与不带 /v1 的路径，支持 OpenAI Responses API、Chat Completions 与 Anthropic Messages。",
                en: "Supports both /v1 and root paths across OpenAI Responses API, Chat Completions, and Anthropic Messages."
            ),
            trailing: {
                StatusBadge(
                    text: store.isGatewayOnline
                        ? lang.text(zh: "网关在线", en: "Online")
                        : lang.text(zh: "网关离线", en: "Gateway Offline"),
                    tone: store.isGatewayOnline ? .positive : .warning
                )
            }
        ) {
            VStack(alignment: .leading, spacing: 14) {
                endpointRow(
                    copyID: "openai-base",
                    label: lang.text(zh: "OpenAI / Responses 地址", en: "OpenAI / Responses Base URL"),
                    value: summary.openAIBaseURL,
                    hint: lang.text(
                        zh: "兼容 /v1/responses、/responses、/v1/chat/completions 与 /v1/models",
                        en: "Supports /v1/responses, /responses, /v1/chat/completions, and /v1/models"
                    ),
                    palette: palette
                )

                endpointRow(
                    copyID: "anthropic-base",
                    label: lang.text(zh: "Anthropic 接口地址", en: "Anthropic Base URL"),
                    value: summary.anthropicBaseURL,
                    hint: lang.text(
                        zh: "兼容 /v1/messages、/messages 与 /v1/messages/count_tokens",
                        en: "Supports /v1/messages, /messages, and /v1/messages/count_tokens"
                    ),
                    palette: palette
                )

                endpointRow(
                    copyID: "api-key",
                    label: lang.text(zh: "API Key（本机任意非空值）", en: "API Key (Any Non-Empty String)"),
                    value: summary.apiKeyPlaceholder,
                    hint: nil,
                    palette: palette
                )

                Divider().overlay(palette.dividerSubtle)

                VStack(alignment: .leading, spacing: 8) {
                    Text(lang.text(zh: "默认接入模型（下方配置与命令会同步更新）", en: "Default Model (Syncs Snippets & One-Click Setup)"))
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(palette.textSecondary)

                    HStack(spacing: 8) {
                        ForEach(summary.models, id: \.self) { model in
                            let selected = store.selectedConnectModel == model
                            Button {
                                store.selectedConnectModel = model
                            } label: {
                                Text(model)
                                    .font(.system(size: 12, weight: selected ? .semibold : .regular, design: .monospaced))
                                    .foregroundStyle(selected ? palette.onPrimary : palette.textPrimary)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 6)
                                    .background(
                                        selected ? palette.primaryFill : palette.surfaceChip,
                                        in: Capsule()
                                    )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                Divider().overlay(palette.dividerSubtle)

                HStack(spacing: 10) {
                    Button {
                        Task { await store.testGatewayConnection(lang: lang) }
                    } label: {
                        Label(
                            lang.text(zh: "自检网关连通性", en: "Test Gateway"),
                            systemImage: "waveform.path.ecg"
                        )
                    }
                    .buttonStyle(.geminiTonal)
                    .disabled(store.isTestingGateway)

                    Button {
                        copyToClipboard(store.curlResponsesTestCommand(), key: "curl-test")
                    } label: {
                        Label(
                            copiedKey == "curl-test"
                                ? lang.text(zh: "已复制 curl 测试命令", en: "Copied curl Test")
                                : lang.text(zh: "复制 Responses 测试命令", en: "Copy Responses curl Test"),
                            systemImage: copiedKey == "curl-test" ? "checkmark" : "terminal"
                        )
                    }
                    .buttonStyle(.geminiGhost)
                }
            }
        }
    }

    private func endpointRow(
        copyID: String,
        label: String,
        value: String,
        hint: String?,
        palette: GeminiPalette
    ) -> some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(label)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(palette.textSecondary)
                Text(value)
                    .font(.system(size: 13, weight: .medium, design: .monospaced))
                    .foregroundStyle(palette.textPrimary)
                    .textSelection(.enabled)
                if let hint {
                    Text(hint)
                        .font(.system(size: 11.5))
                        .foregroundStyle(palette.textTertiary)
                }
            }
            Spacer()
            Button {
                copyToClipboard(value, key: copyID)
            } label: {
                Label(
                    copiedKey == copyID
                        ? lang.text(zh: "已复制", en: "Copied")
                        : lang.text(zh: "复制", en: "Copy"),
                    systemImage: copiedKey == copyID ? "checkmark" : "doc.on.doc"
                )
            }
            .buttonStyle(.geminiTonalCompact)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(palette.surfaceChip.opacity(0.6), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private func oneClickClientCard(client: ConnectClientStatus, palette: GeminiPalette) -> some View {
        let isBusy = store.mutatingConnectClients.contains(client.id)
        let isExpanded = expandedSnippets.contains(client.id)

        let badgeText: String
        let badgeTone: StatusTone
        if client.isConfigured && client.matchesCurrentGateway {
            badgeText = lang.text(zh: "已配置", en: "Configured")
            badgeTone = .positive
        } else if client.isConfigured {
            badgeText = lang.text(zh: "需同步地址", en: "URL Mismatch")
            badgeTone = .warning
        } else {
            badgeText = lang.text(zh: "未配置", en: "Not Configured")
            badgeTone = .neutral
        }

        return SectionCard(
            title: client.name,
            subtitle: clientSubtitle(client.id),
            trailing: {
                StatusBadge(text: badgeText, tone: badgeTone)
            }
        ) {
            VStack(alignment: .leading, spacing: 12) {
                if let path = client.configPath {
                    Text(path)
                        .font(.system(size: 11.5, design: .monospaced))
                        .foregroundStyle(palette.textTertiary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .textSelection(.enabled)
                }

                if let cmd = client.launchCommand {
                    HStack(spacing: 10) {
                        Text(cmd)
                            .font(.system(size: 12, design: .monospaced))
                            .foregroundStyle(palette.textPrimary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .textSelection(.enabled)
                        Spacer()
                        Button {
                            copyToClipboard(cmd, key: "cmd-\(client.id.rawValue)")
                        } label: {
                            Label(
                                copiedKey == "cmd-\(client.id.rawValue)"
                                    ? lang.text(zh: "已复制", en: "Copied")
                                    : lang.text(zh: "复制命令", en: "Copy Command"),
                                systemImage: copiedKey == "cmd-\(client.id.rawValue)" ? "checkmark" : "doc.on.doc"
                            )
                        }
                        .buttonStyle(.geminiTonalCompact)
                    }
                    .padding(.horizontal, 11)
                    .padding(.vertical, 8)
                    .background(palette.surfaceChip.opacity(0.6), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                }

                if isExpanded {
                    snippetBox(client.snippet, copyID: "snip-\(client.id.rawValue)", palette: palette)
                }

                Divider().overlay(palette.dividerSubtle)

                HStack(spacing: 10) {
                    if isBusy {
                        ProgressView().controlSize(.small)
                        Text(lang.text(zh: "正在写入配置…", en: "Applying configuration…"))
                            .font(.system(size: 12.5))
                            .foregroundStyle(palette.textSecondary)
                    } else {
                        Button {
                            Task { await store.configureClient(client.id) }
                        } label: {
                            Label(
                                client.isConfigured
                                    ? lang.text(zh: "更新配置", en: "Update Config")
                                    : lang.text(zh: "一键配置", en: "One-Click Configure"),
                                systemImage: "wand.and.stars"
                            )
                        }
                        .buttonStyle(.geminiPrimary)

                        if client.isConfigured {
                            Button(lang.text(zh: "移除配置", en: "Remove")) {
                                Task { await store.removeClientConfig(client.id) }
                            }
                            .buttonStyle(.geminiTonal)
                        }

                        Button(
                            isExpanded
                                ? lang.text(zh: "收起配置预览", en: "Hide Preview")
                                : lang.text(zh: "查看配置内容", en: "Preview Config")
                        ) {
                            if isExpanded {
                                expandedSnippets.remove(client.id)
                            } else {
                                expandedSnippets.insert(client.id)
                            }
                        }
                        .buttonStyle(.geminiGhost)
                    }
                }
            }
        }
    }

    private func manualClientCard(client: ConnectClientStatus, palette: GeminiPalette) -> some View {
        SectionCard(
            title: client.name,
            subtitle: clientSubtitle(client.id),
            trailing: {
                StatusBadge(text: lang.text(zh: "复制即用", en: "Copy & Paste"), tone: .neutral)
            }
        ) {
            VStack(alignment: .leading, spacing: 10) {
                snippetBox(client.snippet, copyID: "manual-\(client.id.rawValue)", palette: palette)
            }
        }
    }

    private func snippetBox(_ text: String, copyID: String, palette: GeminiPalette) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Spacer()
                Button {
                    copyToClipboard(text, key: copyID)
                } label: {
                    Label(
                        copiedKey == copyID
                            ? lang.text(zh: "已复制", en: "Copied")
                            : lang.text(zh: "复制配置", en: "Copy Config"),
                        systemImage: copiedKey == copyID ? "checkmark" : "doc.on.doc"
                    )
                }
                .buttonStyle(.geminiTonalCompact)
            }
            Text(text)
                .font(.system(size: 11.5, design: .monospaced))
                .foregroundStyle(palette.textPrimary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .textSelection(.enabled)
        }
        .padding(12)
        .background(palette.surfaceChip.opacity(0.6), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private func mcpQuickCard(palette: GeminiPalette) -> some View {
        SectionCard(
            title: lang.text(zh: "MCP 客户端一键注册", en: "MCP Client Registration"),
            subtitle: lang.text(
                zh: "在 Claude Code、Claude Desktop、Cursor 与 Antigravity 中注册 gemini-web-mcp（深度研究、生图、网页检索）。",
                en: "Register gemini-web-mcp in Claude Code, Claude Desktop, Cursor, and Antigravity for Deep Research, image generation, and search."
            ),
            trailing: {
                Button(lang.text(zh: "前往服务模块", en: "Open Modules"), action: openModules)
                    .buttonStyle(.geminiGhost)
            }
        ) {
            VStack(alignment: .leading, spacing: 12) {
                if !store.mcpClients.isEmpty {
                    HStack(spacing: 8) {
                        ForEach(store.mcpClients) { client in
                            let state = client.registered
                                ? lang.text(zh: "已注册", en: "Registered")
                                : (client.detected
                                    ? lang.text(zh: "已检测到", en: "Detected")
                                    : lang.text(zh: "未找到", en: "Not found"))
                            StatusBadge(
                                text: "\(client.name): \(state)",
                                tone: client.registered ? .positive : (client.detected ? .warning : .neutral)
                            )
                        }
                    }
                }

                HStack(spacing: 10) {
                    Button {
                        Task { await store.performModuleAction(.mcp, action: .install) }
                    } label: {
                        Label(
                            lang.text(zh: "一键注册 MCP 到已检测客户端", en: "Register MCP in Detected Clients"),
                            systemImage: "puzzlepiece.extension"
                        )
                    }
                    .buttonStyle(.geminiPrimary)
                    .disabled(store.mutatingModules.contains(.mcp))

                    Button {
                        copyToClipboard(store.mcpConfigSnippet(), key: "mcp-json")
                    } label: {
                        Label(
                            copiedKey == "mcp-json"
                                ? lang.text(zh: "已复制", en: "Copied")
                                : lang.text(zh: "复制 MCP JSON", en: "Copy MCP JSON"),
                            systemImage: copiedKey == "mcp-json" ? "checkmark" : "doc.on.doc"
                        )
                    }
                    .buttonStyle(.geminiTonal)
                }
            }
        }
    }

    private func clientSubtitle(_ id: ConnectClientID) -> String {
        switch id {
        case .codex:
            return lang.text(
                zh: "仅写入 [model_providers.gemini-web] 与 [profiles.gemini-web]（wire_api = responses），不影响你的默认配置。",
                en: "Adds only [model_providers.gemini-web] and [profiles.gemini-web] (wire_api = responses) without altering your default provider."
            )
        case .claudeCode:
            return lang.text(
                zh: "自动写入 ~/.claude/settings.json 的 ANTHROPIC_BASE_URL 与 ANTHROPIC_API_KEY，或直接复制上方单次启动命令。",
                en: "Writes ANTHROPIC_BASE_URL and ANTHROPIC_API_KEY to ~/.claude/settings.json, or copy the one-shot launch command above."
            )
        case .openCode:
            return lang.text(
                zh: "写入 OpenAI 兼容的 gemini-web Provider 与 Gemini 4 全系列模型。",
                en: "Adds an OpenAI-compatible gemini-web provider with all Gemini 4 models."
            )
        case .cursor:
            return lang.text(
                zh: "在 Cursor Settings -> Models 中开启 Override OpenAI Base URL 并填入下方字段。",
                en: "Enable Override OpenAI Base URL in Cursor Settings -> Models and paste the fields below."
            )
        case .genericOpenAI:
            return lang.text(
                zh: "适用于 Cherry Studio、Chatbox、Open WebUI、Continue 及任何 OpenAI / Responses / Anthropic 客户端。",
                en: "Works with Cherry Studio, Chatbox, Open WebUI, Continue, and any OpenAI, Responses, or Anthropic client."
            )
        }
    }

    private func copyToClipboard(_ text: String, key: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        copiedKey = key
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.8) {
            if copiedKey == key {
                copiedKey = nil
            }
        }
    }
}
