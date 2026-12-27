import AppKit
import GeminiWebCoreKit
import SwiftUI

struct ConnectView: View {
    @Bindable var store: AppStore
    let openModules: () -> Void
    var embeddedInShell: Bool = false

    @State var copiedKey: String?
    @State var copyResetTask: Task<Void, Never>?
    @State var expandedClient: ConnectClientID?

    // LAN sharing draft state (explicit apply)
    @State private var draftLANEnabled: Bool = false
    @State private var draftRequireAPIKey: Bool = false
    @State private var draftLANKey: String = ""
    @State private var didSyncLANDraft: Bool = false
    @State private var lastSyncedLANEnabled: Bool = false
    @State private var lastSyncedLANKey: String = ""

    @Environment(\.colorScheme) var colorScheme
    @Environment(\.studioLang) var lang

    var body: some View {
        let palette = GeminiPalette(scheme: colorScheme)
        let summary = store.connectEndpointSummary

        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if !embeddedInShell {
                    GeminiPageHeader(
                        title: lang.text(zh: "接入", en: "Connect")
                    )
                }

                endpointsCard(summary: summary, palette: palette)
                clientsCard(palette: palette)
                lanSharingCard(palette: palette)
                genericClientCard(palette: palette)
            }
            .frame(maxWidth: 920, alignment: .leading)
            .padding(.horizontal, 28)
            .padding(.top, 16)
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
        .onChange(of: store.apiKey) { _, newValue in
            Task { await store.refreshClientConnections() }
            let trimmedNew = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
            if !didSyncLANDraft || draftLANKey == lastSyncedLANKey {
                draftLANKey = trimmedNew
                draftRequireAPIKey = !trimmedNew.isEmpty
                lastSyncedLANKey = trimmedNew
                didSyncLANDraft = true
            }
        }
        .onChange(of: store.lanSharingEnabled) { _, newValue in
            if !didSyncLANDraft || draftLANEnabled == lastSyncedLANEnabled {
                draftLANEnabled = newValue
                lastSyncedLANEnabled = newValue
                didSyncLANDraft = true
            }
        }
    }

    private func syncLANDraftFromStore(force: Bool = false) {
        guard force || !didSyncLANDraft else { return }
        let enabled = store.lanSharingEnabled
        let currentKey = store.apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        draftLANEnabled = enabled
        draftLANKey = currentKey
        draftRequireAPIKey = !currentKey.isEmpty
        lastSyncedLANEnabled = enabled
        lastSyncedLANKey = currentKey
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
                    Menu {
                        Button("/v1/responses") { copyToClipboard(store.curlResponsesTestCommand(), key: "curl-responses") }
                        Button("/v1/chat/completions") { copyToClipboard(buildCurlChatCommand(summary: summary), key: "curl-chat") }
                        Button("/v1/messages") { copyToClipboard(buildCurlMessagesCommand(summary: summary), key: "curl-messages") }
                    } label: {
                        Label(lang.text(zh: "测试命令", en: "Test curl"), systemImage: "terminal")
                    }
                    .buttonStyle(.geminiTonalCompact)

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
        let hasPendingChange = store.lanSharingEnabled != draftLANEnabled
        let expanded = store.lanSharingEnabled || draftLANEnabled || hasPendingChange

        return SectionCard(
            title: lang.text(zh: "局域网多设备共享", en: "LAN Multi-Device Sharing"),
            trailing: {
                HStack(spacing: 10) {
                    InlineStatusDot(
                        text: store.lanSharingEnabled
                            ? lang.text(zh: "共享已开启", en: "Sharing Active")
                            : lang.text(zh: "仅本机", en: "Loopback Only"),
                        tone: store.lanSharingEnabled ? .positive : .neutral
                    )
                    Toggle(
                        "",
                        isOn: $draftLANEnabled
                    )
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .controlSize(.small)
                    .disabled(store.lanSharingBusy)
                }
            }
        ) {
            if expanded {
                VStack(alignment: .leading, spacing: 12) {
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
}
