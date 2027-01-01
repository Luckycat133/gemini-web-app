import GeminiWebCoreKit
import SwiftUI

extension ConnectView {
    // MARK: - Card 2: LAN Sharing & Remote Sync

    func lanSharingCard(palette: GeminiPalette) -> some View {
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
                    StudioToggleRow(
                        title: lang.text(zh: "局域网访问需要 API Key", en: "Require API Key for LAN Access"),
                        isOn: $draftRequireAPIKey,
                        disabled: store.lanSharingBusy
                    )

                    if draftRequireAPIKey {
                        HStack(spacing: 8) {
                            StudioTextField(
                                placeholder: lang.text(zh: "输入自定义 API Key", en: "Enter custom API Key"),
                                text: $draftLANKey,
                                monospaced: true
                            )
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
