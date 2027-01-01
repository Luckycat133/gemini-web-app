import GeminiWebCoreKit
import SwiftUI

extension ModulesView {
    // MARK: - MCP Selective Per-Client Switches

    func mcpSelectiveClientsSection(palette: GeminiPalette, isBusy: Bool) -> some View {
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

    func unifiedWebTaskApproverSubsection(palette: GeminiPalette) -> some View {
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
