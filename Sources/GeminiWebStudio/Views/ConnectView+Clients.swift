import AppKit
import GeminiWebCoreKit
import SwiftUI

extension ConnectView {
    func clientsCard(palette: GeminiPalette) -> some View {
        let clientRows = store.clientConnections.filter { $0.id != .genericOpenAI }
        return SectionCard(
            title: lang.text(zh: "主流客户端接入", en: "Client Setup"),
            subtitle: lang.text(zh: "Codex、OpenCode 与 Zed 仅添加隔离 Provider，Claude Code 写入 env（首次修改自动备份 .bak）。", en: "Codex, OpenCode, and Zed add an isolated provider while Claude Code sets env (auto .bak backup on first edit)."),
            trailing: { Button(lang.text(zh: "前往服务模块", en: "Open Modules"), action: openModules).buttonStyle(.geminiGhost) }
        ) {
            VStack(spacing: 0) {
                ForEach(Array(clientRows.enumerated()), id: \.element.id) { idx, client in
                    if idx > 0 { Divider().overlay(palette.dividerSubtle).padding(.vertical, 10) }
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
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 8) {
                        Text(client.name).font(.system(size: 13.5, weight: .semibold)).foregroundStyle(palette.textPrimary).lineLimit(1)
                        if client.supportsOneClick {
                            InlineStatusDot(
                                text: client.isConfigured ? (client.matchesCurrentGateway ? lang.text(zh: "已配置", en: "Configured") : lang.text(zh: "需同步地址", en: "URL Mismatch")) : lang.text(zh: "未配置", en: "Not Configured"),
                                tone: client.isConfigured ? (client.matchesCurrentGateway ? .positive : .warning) : .neutral
                            )
                        }
                        if client.id == .codex && client.isActiveDefault {
                            InlineStatusDot(text: lang.text(zh: "默认已指向 Gemini", en: "Default: Gemini"), tone: .accent)
                        }
                    }
                    Text(client.configPath.map { ($0 as NSString).abbreviatingWithTildeInPath } ?? client.snippetTitle)
                        .font(.system(size: 11.5, design: .monospaced)).foregroundStyle(palette.textTertiary).lineLimit(1).truncationMode(.middle)
                }
                Spacer(minLength: 12)
                if isBusy {
                    ProgressView().controlSize(.small)
                } else {
                    HStack(spacing: 6) {
                        if client.supportsOneClick {
                            Button(client.isConfigured ? lang.text(zh: "更新", en: "Update") : lang.text(zh: "一键配置", en: "One-Click Configure")) {
                                Task { await store.configureClient(client.id) }
                            }.buttonStyle(.geminiPrimaryCompact).fixedSize(horizontal: true, vertical: false)
                            if client.isConfigured {
                                Button { Task { await store.removeClientConfig(client.id) } } label: {
                                    Image(systemName: "trash").font(.system(size: 11.5)).foregroundStyle(palette.textSecondary)
                                        .frame(width: 28, height: 26).background(palette.surfaceChip, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                                }.buttonStyle(.plain).help(lang.text(zh: "移除配置", en: "Remove"))
                            }
                        } else {
                            let key = "copy-\(client.id.rawValue)"
                            Button { copyToClipboard(client.snippet, key: key) } label: {
                                Label(copiedKey == key ? lang.text(zh: "已复制", en: "Copied") : lang.text(zh: "复制", en: "Copy"), systemImage: copiedKey == key ? "checkmark" : "doc.on.doc").lineLimit(1)
                            }.buttonStyle(.geminiPrimaryCompact).fixedSize(horizontal: true, vertical: false)
                        }
                    }
                }
            }

            if client.id == .codex {
                Text(lang.text(zh: "已同步 ~/.codex/gemini-web-models.json；设为默认后重启 Codex 即可在模型列表看到全部 Gemini 4 模型，随时可一键恢复 OpenAI。", en: "Synced ~/.codex/gemini-web-models.json; restart Codex after setting default to see all Gemini 4 models, or restore OpenAI anytime."))
                    .font(.system(size: 11.5)).foregroundStyle(palette.textSecondary).fixedSize(horizontal: false, vertical: true)
            }

            if !isBusy {
                HStack(spacing: 8) {
                    if client.id == .codex && client.supportsOneClick {
                        Button(client.isActiveDefault ? lang.text(zh: "恢复 OpenAI 默认", en: "Restore OpenAI Default") : lang.text(zh: "设为默认并同步模型列表", en: "Set Default & Sync Models")) {
                            Task { await store.setCodexDefaultProvider(enabled: !client.isActiveDefault) }
                        }.buttonStyle(.geminiTonalCompact).fixedSize(horizontal: true, vertical: false)
                    }
                    if let cmd = client.launchCommand, client.supportsOneClick {
                        let key = "cmd-\(client.id.rawValue)"
                        Button { copyToClipboard(cmd, key: key) } label: {
                            Label(copiedKey == key ? lang.text(zh: "已复制", en: "Copied") : lang.text(zh: "复制启动命令", en: "Copy Launch Cmd"), systemImage: copiedKey == key ? "checkmark" : "terminal").lineLimit(1)
                        }.buttonStyle(.geminiTonalCompact).fixedSize(horizontal: true, vertical: false)
                    }
                    Button(isExpanded ? lang.text(zh: "收起", en: "Hide") : lang.text(zh: "查看配置", en: "View Config")) {
                        withAnimation(StudioMotion.easeInOut(reduceMotion: reduceMotion)) { expandedClient = isExpanded ? nil : client.id }
                    }.buttonStyle(.geminiTonalCompact).fixedSize(horizontal: true, vertical: false)
                    Spacer()
                }
            }

            if isExpanded {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text(client.snippetTitle).font(.system(size: 11, weight: .medium)).foregroundStyle(palette.textSecondary)
                        Spacer()
                        let key = "snippet-\(client.id.rawValue)"
                        Button { copyToClipboard(client.snippet, key: key) } label: {
                            Label(copiedKey == key ? lang.text(zh: "已复制全部", en: "Copied All") : lang.text(zh: "复制全部", en: "Copy All"), systemImage: copiedKey == key ? "checkmark" : "doc.on.doc")
                        }.buttonStyle(.geminiTonalCompact)
                    }
                    Text(client.snippet).font(.system(size: 11.5, design: .monospaced)).foregroundStyle(palette.textPrimary)
                        .frame(maxWidth: .infinity, alignment: .leading).textSelection(.enabled)
                }
                .padding(10).studioSurface(palette, cornerRadius: 8)
            }
        }
        .padding(8).background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(palette.surfaceHover.opacity(0.35)))
    }

    func lanSharingCard(palette: GeminiPalette) -> some View {
        let expanded = store.lanSharingEnabled || draftLANEnabled || (store.lanSharingEnabled != draftLANEnabled)
        return SectionCard(
            title: lang.text(zh: "局域网多设备共享", en: "LAN Multi-Device Sharing"),
            trailing: {
                HStack(spacing: 10) {
                    InlineStatusDot(text: store.lanSharingEnabled ? lang.text(zh: "共享已开启", en: "Sharing Active") : lang.text(zh: "仅本机", en: "Loopback Only"), tone: store.lanSharingEnabled ? .positive : .neutral)
                    Toggle("", isOn: $draftLANEnabled).labelsHidden().toggleStyle(.switch).controlSize(.small).disabled(store.lanSharingBusy)
                }
            }
        ) {
            if expanded {
                VStack(alignment: .leading, spacing: 12) {
                    StudioToggleRow(title: lang.text(zh: "局域网访问需要 API Key", en: "Require API Key for LAN Access"), isOn: $draftRequireAPIKey, disabled: store.lanSharingBusy)
                    if draftRequireAPIKey {
                        HStack(spacing: 8) {
                            StudioTextField(placeholder: lang.text(zh: "输入自定义 API Key", en: "Enter custom API Key"), text: $draftLANKey, monospaced: true).disabled(store.lanSharingBusy)
                            Button { draftLANKey = LANSharingService.generateRandomKey() } label: {
                                Label(lang.text(zh: "随机生成", en: "Generate"), systemImage: "dice")
                            }.buttonStyle(.geminiTonalCompact).disabled(store.lanSharingBusy)
                            Button { copyToClipboard(draftLANKey, key: "lan-draft-key") } label: {
                                Image(systemName: copiedKey == "lan-draft-key" ? "checkmark" : "doc.on.doc").font(.system(size: 11.5, weight: .medium))
                                    .foregroundStyle(copiedKey == "lan-draft-key" ? palette.positive : palette.textSecondary)
                                    .frame(width: 26, height: 24).background(palette.surfaceChip, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                            }.buttonStyle(.plain).disabled(draftLANKey.isEmpty).help(lang.text(zh: "复制密钥", en: "Copy Key"))
                        }
                    }
                    HStack(spacing: 10) {
                        Button {
                            let (en, reqKey) = (draftLANEnabled, draftRequireAPIKey)
                            let custom = reqKey ? draftLANKey.trimmingCharacters(in: .whitespacesAndNewlines) : nil
                            Task { await store.setLANSharing(enabled: en, customAPIKey: custom, requireAPIKey: reqKey); syncLANDraftFromStore(force: true) }
                        } label: {
                            if store.lanSharingBusy {
                                HStack(spacing: 6) { ProgressView().controlSize(.small); Text(lang.text(zh: "正在重载服务…", en: "Reloading LaunchAgent…")) }
                            } else {
                                Label(lang.text(zh: "应用共享设置", en: "Apply Sharing Settings"), systemImage: "arrow.triangle.2.circlepath")
                            }
                        }.buttonStyle(.geminiPrimaryCompact).disabled(store.lanSharingBusy)

                        if store.lanSharingEnabled, let lanURL = store.lanSharingURL {
                            Button { copyToClipboard(lanURL, key: "lan-url") } label: {
                                Label(copiedKey == "lan-url" ? lang.text(zh: "已复制地址", en: "URL Copied") : lanURL, systemImage: copiedKey == "lan-url" ? "checkmark" : "link")
                                    .font(.system(size: 11, design: .monospaced)).lineLimit(1)
                            }.buttonStyle(.geminiTonalCompact)
                            Button { copyToClipboard(formatRemoteSyncBundle(store.remoteSyncBundle()), key: "remote-sync-bundle") } label: {
                                Label(copiedKey == "remote-sync-bundle" ? lang.text(zh: "已复制同步配置", en: "Sync Bundle Copied") : lang.text(zh: "复制多设备同步配置", en: "Copy Multi-Device Sync Config"), systemImage: copiedKey == "remote-sync-bundle" ? "checkmark" : "square.on.square.on.square")
                            }.buttonStyle(.geminiTonalCompact)
                        }
                        Spacer()
                    }
                }
            }
        }
    }

    func genericClientCard(palette: GeminiPalette) -> some View {
        let snippet = store.clientConnections.first { $0.id == .genericOpenAI }?.snippet ?? ""
        return SectionCard(
            title: lang.text(zh: "通用 OpenAI / Anthropic 客户端", en: "Generic OpenAI / Anthropic Clients"),
            subtitle: lang.text(zh: "适用于 Cherry Studio、Chatbox、Open WebUI 等支持自定义接口的任意应用", en: "For Cherry Studio, Chatbox, Open WebUI, or any app supporting custom endpoints."),
            trailing: {
                Button { copyToClipboard(snippet, key: "generic-snippet") } label: {
                    Label(copiedKey == "generic-snippet" ? lang.text(zh: "已复制", en: "Copied") : lang.text(zh: "复制配置", en: "Copy Config"), systemImage: copiedKey == "generic-snippet" ? "checkmark" : "doc.on.doc")
                }.buttonStyle(.geminiTonalCompact).disabled(snippet.isEmpty)
            }
        ) {
            if snippet.isEmpty {
                Text(lang.text(zh: "正在加载配置片段…", en: "Loading configuration snippet…")).font(.system(size: 12)).foregroundStyle(palette.textTertiary)
            } else {
                Text(snippet).font(.system(size: 11.5, design: .monospaced)).foregroundStyle(palette.textPrimary)
                    .frame(maxWidth: .infinity, alignment: .leading).textSelection(.enabled).padding(10).studioSurface(palette, cornerRadius: 8)
            }
        }
    }

    func compactCopyRow(id: String, label: String, value: String, palette: GeminiPalette) -> some View {
        HStack(spacing: 12) {
            Text(label).font(.system(size: 12, weight: .medium)).foregroundStyle(palette.textSecondary).frame(width: 130, alignment: .leading)
            Text(value).font(.system(size: 12.5, design: .monospaced)).foregroundStyle(palette.textPrimary).lineLimit(1).truncationMode(.middle).textSelection(.enabled)
            Spacer()
            Button { copyToClipboard(value, key: id) } label: {
                Image(systemName: copiedKey == id ? "checkmark" : "doc.on.doc").font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(copiedKey == id ? palette.positive : palette.textSecondary)
                    .frame(width: 26, height: 24).background(palette.surfaceChip, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            }.buttonStyle(.plain).help(lang.text(zh: "复制", en: "Copy"))
        }
        .padding(.horizontal, 10).padding(.vertical, 6).studioSurface(palette, cornerRadius: 8)
    }

    func copyToClipboard(_ text: String, key: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        copiedKey = key
        copyResetTask?.cancel()
        copyResetTask = Task { try? await Task.sleep(for: .seconds(1.6)); if !Task.isCancelled, copiedKey == key { copiedKey = nil } }
    }

    private func formatRemoteSyncBundle(_ b: RemoteSyncBundle) -> String {
        "# Gemini Web Gateway Remote Sync Bundle\n# Endpoint: \(b.targetBaseURL)\n# Model: \(b.model)\n\n## Shell Env\n\(b.shellEnvExport)\n\n## Codex (~/.codex/config.toml)\n\(b.codexConfigTOML)\n\n## Claude Code (~/.claude/settings.json)\n\(b.claudeCodeJSON)\n\n## OpenCode (~/.config/opencode/opencode.json)\n\(b.openCodeJSON)"
    }
}
