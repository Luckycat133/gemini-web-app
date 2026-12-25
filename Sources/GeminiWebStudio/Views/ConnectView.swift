import AppKit
import GeminiWebCoreKit
import SwiftUI

struct ConnectView: View {
    @Bindable var store: AppStore
    let openModules: () -> Void

    @State private var copiedKey: String?
    @State private var copyResetTask: Task<Void, Never>?
    @State private var expandedClient: ConnectClientID?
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
                        zh: "复制本机接口参数，或一键写入 Codex、Claude Code、OpenCode、Zed 配置。",
                        en: "Copy local gateway endpoints or one-click configure Codex, Claude Code, OpenCode, and Zed."
                    )
                )

                endpointsCard(summary: summary, palette: palette)
                clientsCard(palette: palette)
            }
            .padding(.horizontal, 28)
            .padding(.top, 8)
            .padding(.bottom, 28)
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
        .onChange(of: store.apiKey) { _, _ in
            Task { await store.refreshClientConnections() }
        }
    }

    private func endpointsCard(summary: GatewayEndpointSummary, palette: GeminiPalette) -> some View {
        SectionCard(
            title: lang.text(zh: "接口地址与默认模型", en: "Gateway Endpoints & Default Model"),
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
                    Spacer()
                    Button {
                        copyToClipboard(store.curlResponsesTestCommand(), key: "curl-test")
                    } label: {
                        Label(
                            copiedKey == "curl-test"
                                ? lang.text(zh: "已复制", en: "Copied")
                                : "curl",
                            systemImage: copiedKey == "curl-test" ? "checkmark" : "terminal"
                        )
                    }
                    .buttonStyle(.geminiTonalCompact)
                }

                Divider().overlay(palette.dividerSubtle).padding(.vertical, 2)

                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 10) {
                        Toggle(
                            lang.text(zh: "局域网多设备共享", en: "LAN Multi-Device Sharing"),
                            isOn: Binding(
                                get: { store.lanSharingEnabled },
                                set: { enabled in
                                    Task { await store.setLANSharing(enabled: enabled) }
                                }
                            )
                        )
                        .toggleStyle(.switch)
                        .controlSize(.small)
                        .disabled(store.lanSharingBusy)
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(palette.textPrimary)

                        Spacer()

                        if store.lanSharingBusy {
                            ProgressView().controlSize(.small)
                        } else if let lanURL = store.lanSharingURL, store.lanSharingEnabled {
                            Text(lanURL)
                                .font(.system(size: 11.5, design: .monospaced))
                                .foregroundStyle(palette.textSecondary)
                                .lineLimit(1)
                                .truncationMode(.middle)
                                .textSelection(.enabled)
                            Button {
                                copyToClipboard(lanURL, key: "lan-url")
                            } label: {
                                Image(systemName: copiedKey == "lan-url" ? "checkmark" : "doc.on.doc")
                                    .font(.system(size: 11, weight: .medium))
                                    .foregroundStyle(copiedKey == "lan-url" ? palette.positive : palette.textSecondary)
                                    .frame(width: 24, height: 22)
                                    .background(palette.surfaceChip, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                            }
                            .buttonStyle(.plain)
                            .help(lang.text(zh: "复制", en: "Copy"))
                        }
                    }

                    if store.lanSharingEnabled {
                        Text(
                            lang.text(
                                zh: "仅在主机 Mac 刷新 Cookie，其他设备连本网关即可。",
                                en: "Refresh cookies on this host Mac only; connect other devices to this gateway."
                            )
                        )
                        .font(.system(size: 11))
                        .foregroundStyle(palette.textTertiary)
                    }
                }
            }
        }
    }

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

    private func clientsCard(palette: GeminiPalette) -> some View {
        SectionCard(
            title: lang.text(zh: "客户端快捷接入", en: "Client Setup"),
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
                ForEach(Array(store.clientConnections.enumerated()), id: \.element.id) { index, client in
                    if index > 0 {
                        Divider().overlay(palette.dividerSubtle).padding(.vertical, 8)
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
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 8) {
                        Text(client.name)
                            .font(.system(size: 13.5, weight: .semibold))
                            .foregroundStyle(palette.textPrimary)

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
                    }

                    Text(client.configPath.map { ($0 as NSString).abbreviatingWithTildeInPath } ?? client.snippetTitle)
                        .font(.system(size: 11.5, design: .monospaced))
                        .foregroundStyle(palette.textTertiary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }

                Spacer()

                if isBusy {
                    ProgressView().controlSize(.small)
                } else {
                    if let cmd = client.launchCommand, client.supportsOneClick {
                        Button {
                            copyToClipboard(cmd, key: "cmd-\(client.id.rawValue)")
                        } label: {
                            Label(
                                copiedKey == "cmd-\(client.id.rawValue)"
                                    ? lang.text(zh: "已复制", en: "Copied")
                                    : lang.text(zh: "复制命令", en: "Copy Command"),
                                systemImage: copiedKey == "cmd-\(client.id.rawValue)" ? "checkmark" : "terminal"
                            )
                        }
                        .buttonStyle(.geminiTonalCompact)
                    }

                    Button {
                        withAnimation(.easeInOut(duration: 0.16)) {
                            expandedClient = isExpanded ? nil : client.id
                        }
                    } label: {
                        Text(
                            isExpanded
                                ? lang.text(zh: "收起", en: "Hide")
                                : lang.text(zh: "查看", en: "Preview")
                        )
                    }
                    .buttonStyle(.geminiTonalCompact)

                    if client.supportsOneClick {
                        Button {
                            Task { await store.configureClient(client.id) }
                        } label: {
                            Text(
                                client.isConfigured
                                    ? lang.text(zh: "更新", en: "Update")
                                    : lang.text(zh: "一键配置", en: "One-Click Configure")
                            )
                        }
                        .buttonStyle(.geminiPrimaryCompact)

                        if client.isConfigured {
                            Button {
                                Task { await store.removeClientConfig(client.id) }
                            } label: {
                                Image(systemName: "trash")
                                    .font(.system(size: 11.5))
                                    .foregroundStyle(palette.textSecondary)
                                    .frame(width: 26, height: 24)
                                    .background(palette.surfaceChip, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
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
                        }
                        .buttonStyle(.geminiPrimaryCompact)
                    }
                }
            }

            if isExpanded {
                VStack(alignment: .leading, spacing: 6) {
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
