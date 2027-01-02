import AppKit
import GeminiWebCoreKit
import SwiftUI

struct ApproverWorkspaceView: View {
    private enum BackendOption: String, CaseIterable, Identifiable {
        case auto, native, cuaDriver = "cua-driver"
        var id: String { rawValue }
        func label(in lang: ResolvedStudioLanguage) -> String {
            switch self { case .auto: lang.text(zh: "自动", en: "Auto"); case .native: lang.text(zh: "原生 AX", en: "Native AX"); case .cuaDriver: "cua-driver" }
        }
    }

    @Bindable var store: AppStore
    @State var draftConfig = ApproverConfig()
    @State var draftDenyText = ""
    @State var draftIgnoreText = ""
    @State var draftExtraAllowText = ""
    @State var draftExtraAlwaysAllowText = ""
    @State private var showServiceDetails = false
    @Environment(\.colorScheme) var colorScheme
    @Environment(\.studioLang) var lang

    private var approveModule: ModuleStatus {
        store.modules.first { $0.kind == .approve }
            ?? ModuleStatus(kind: .approve, binaryPath: nil, binaryInstalled: false, serviceInstalled: false, state: .notInstalled)
    }

    private var isMutatingApprove: Bool { store.mutatingModules.contains(.approve) }

    private var assembledDraft: ApproverConfig {
        var c = draftConfig
        c.extraDeny = parseRuleList(draftDenyText)
        c.ignoreLabels = parseRuleList(draftIgnoreText)
        c.extraAllow = parseRuleList(draftExtraAllowText)
        c.extraAlwaysAllow = parseRuleList(draftExtraAlwaysAllowText)
        return c
    }

    var isDirty: Bool { assembledDraft != store.approverConfig }

    var body: some View {
        let palette = GeminiPalette(scheme: colorScheme)
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .top, spacing: 14) {
                    macAppApproverCard(palette: palette)
                    webTaskApproverCard(palette: palette)
                }
                .fixedSize(horizontal: false, vertical: true)
                rulesAndPolicyCard(palette: palette)
            }
            .frame(maxWidth: 960, alignment: .leading).frame(maxWidth: .infinity)
            .padding(.horizontal, 24).padding(.top, 14).padding(.bottom, 28)
        }
        .onAppear { syncDraft(from: store.approverConfig) }
        .onChange(of: store.approverConfig) { _, newVal in if !isDirty { syncDraft(from: newVal) } }
    }

    private func macAppApproverCard(palette: GeminiPalette) -> some View {
        let mod = approveModule
        let badgeText = switch mod.state {
        case .running: lang.text(zh: "运行中", en: "Running")
        case .stopped: lang.text(zh: "已停止", en: "Stopped")
        case .configured: lang.text(zh: "就绪 (stdio)", en: "Ready (stdio)")
        case .notInstalled: lang.text(zh: "未安装", en: "Not Installed")
        }
        let badgeTone: StatusTone = switch mod.state { case .running: .positive; case .configured: .accent; case .stopped: .warning; case .notInstalled: .neutral }

        return SectionCard(
            title: lang.text(zh: "Mac 应用自动批准", en: "Mac App Auto-Approver"),
            subtitle: lang.text(zh: "后台监听 Gemini.app 确认弹窗", en: "Watches Gemini.app confirmation prompts"),
            fillHeight: true,
            trailing: {
                HStack(spacing: 8) {
                    HStack(spacing: 6) {
                        if isMutatingApprove { ProgressView().controlSize(.small) }
                        else if !mod.binaryInstalled { Button(lang.text(zh: "安装 CLI", en: "Install CLI")) { Task { await store.installModuleCLI(.approve) } }.buttonStyle(.geminiPrimaryCompact) }
                        else if !mod.serviceInstalled { Button(lang.text(zh: "安装服务", en: "Install Service")) { Task { await store.performModuleAction(.approve, action: .install) } }.buttonStyle(.geminiPrimaryCompact) }
                        else if mod.state == .running {
                            Button(lang.text(zh: "重启", en: "Restart")) { Task { await store.performModuleAction(.approve, action: .restart) } }.buttonStyle(.geminiTonalCompact)
                            Button(lang.text(zh: "停止", en: "Stop")) { Task { await store.performModuleAction(.approve, action: .stop) } }.buttonStyle(.geminiTonalCompact)
                        } else {
                            Button(lang.text(zh: "启动", en: "Start")) { Task { await store.performModuleAction(.approve, action: .start) } }.buttonStyle(.geminiPrimaryCompact)
                        }
                    }
                    StatusBadge(text: badgeText, tone: badgeTone)
                }
            }
        ) {
            VStack(alignment: .leading, spacing: 10) {
                VStack(spacing: 0) {
                    StudioToggleRow(title: lang.text(zh: "优先持久允许", en: "Prefer Persistent Allow"), isOn: $draftConfig.preferPersistentAllow)
                    Divider().overlay(palette.dividerSubtle)
                    StudioToggleRow(title: lang.text(zh: "跨语言结构化识别（Esc / ⌘↩）", en: "Cross-Language Structured Match (Esc / ⌘↩)"), isOn: $draftConfig.approveAllButtons)
                    Divider().overlay(palette.dividerSubtle)
                    StudioToggleRow(title: lang.text(zh: "跳过提问与选择卡片", en: "Skip Clarification Cards"), isOn: $draftConfig.skipQuestions)
                    Divider().overlay(palette.dividerSubtle)
                    StudioToggleRow(title: lang.text(zh: "后台点击后恢复原标签页", en: "Restore Original Tab"), isOn: $draftConfig.restoreTab)
                }
                Spacer(minLength: 2)
                DisclosureGroup(isExpanded: $showServiceDetails) {
                    VStack(alignment: .leading, spacing: 6) {
                        StudioKeyValueRow(label: lang.text(zh: "版本", en: "Version"), value: mod.version ?? "—")
                        StudioKeyValueRow(label: "PID", value: mod.pid.map(String.init) ?? "—", monospaced: true)
                        StudioKeyValueRow(label: "LaunchAgent", value: mod.serviceInstalled ? (ModuleKind.approve.launchAgentLabel ?? "—") : lang.text(zh: "未安装", en: "Not installed"))
                        StudioKeyValueRow(label: lang.text(zh: "路径", en: "Binary"), value: mod.binaryPath.map { ($0 as NSString).abbreviatingWithTildeInPath } ?? "—", monospaced: true)
                        if mod.serviceInstalled {
                            HStack {
                                Spacer()
                                Button(lang.text(zh: "卸载服务", en: "Uninstall Service"), role: .destructive) {
                                    Task { await store.performModuleAction(.approve, action: .uninstall) }
                                }.buttonStyle(.geminiDestructive).disabled(isMutatingApprove)
                            }.padding(.top, 4)
                        }
                    }.padding(.top, 6)
                } label: {
                    Text(lang.text(zh: "服务详情", en: "Service Details")).font(.system(size: 12, weight: .medium)).foregroundStyle(palette.textSecondary)
                }
            }
        }
    }

    private func webTaskApproverCard(palette: GeminiPalette) -> some View {
        let snap = store.stats?.webTaskApprovals ?? store.health?.webTaskApprovals
        let isOnline = store.isGatewayOnline
        let enabled = store.runtimeConfig?.webTaskApprovalsEnabled ?? snap?.enabled ?? store.health?.webTaskApprovalsEnabled ?? false
        let watching = store.runtimeConfig?.taskApprovalWatcherRunning ?? snap?.watcherRunning ?? store.health?.taskApprovalWatcherRunning ?? false
        let preferConv = store.runtimeConfig?.taskPreferConversationAllow ?? snap?.preferConversationAllow ?? store.health?.taskPreferConversationAllow ?? true
        let badgeLabel = !isOnline ? lang.text(zh: "网关离线", en: "Gateway Offline")
            : (enabled && watching ? lang.text(zh: "监听中", en: "Watching") : (enabled ? lang.text(zh: "已启用（空闲）", en: "Enabled (Idle)") : lang.text(zh: "已暂停", en: "Paused")))
        let tone: StatusTone = !isOnline ? .neutral : (snap?.lastError != nil ? .warning : (enabled && watching ? .positive : .neutral))

        return SectionCard(
            title: lang.text(zh: "网页任务自动批准", en: "Web Task Auto-Approver"),
            subtitle: lang.text(zh: "由本地 API 网关托管监听", en: "Managed by local API Gateway"),
            fillHeight: true,
            trailing: { StatusBadge(text: badgeLabel, tone: tone) }
        ) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 10) {
                    StudioMetricTile(label: lang.text(zh: "活跃任务", en: "Active"), value: snap.map { "\($0.activeTasks)" } ?? "—")
                    StudioMetricTile(label: lang.text(zh: "本次批准", en: "Approved"), value: snap.map { "\($0.approvedTotal)" } ?? "—")
                    StudioMetricTile(label: lang.text(zh: "上次扫描", en: "Last Scan"), value: snap?.lastScanAt.map(Formatters.clockTime) ?? "—")
                }
                Divider().overlay(palette.dividerSubtle)
                VStack(spacing: 0) {
                    StudioToggleRow(
                        title: lang.text(zh: "启用网页任务自动批准", en: "Enable Web Task Auto-Approval"),
                        isOn: Binding(get: { enabled }, set: { v in Task { await store.updateGatewayConfig(GatewayConfigPatch(webTaskApprovalsEnabled: v)) } }),
                        disabled: !isOnline || store.isSavingConfig
                    )
                    Divider().overlay(palette.dividerSubtle)
                    StudioToggleRow(
                        title: lang.text(zh: "优先“在此对话中允许”", en: "Prefer \"Allow in this conversation\""),
                        isOn: Binding(get: { preferConv }, set: { v in Task { await store.updateGatewayConfig(GatewayConfigPatch(taskPreferConversationAllow: v)) } }),
                        disabled: !isOnline || store.isSavingConfig
                    )
                }
                Spacer(minLength: 2)
                if let recent = snap?.recentApprovals, !recent.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(lang.text(zh: "近期批准", en: "Recent Approvals")).font(.system(size: 11.5, weight: .medium)).foregroundStyle(palette.textTertiary)
                        HStack(spacing: 6) { ForEach(recent.prefix(3)) { StatusBadge(text: $0.chatId, tone: .positive) } }
                    }
                } else {
                    Text(lang.text(zh: "暂无近期批准记录", en: "No recent approvals yet")).font(.system(size: 12)).foregroundStyle(palette.textTertiary)
                }
                if let lastErr = snap?.lastError, !lastErr.isEmpty { InlineStatusDot(text: lastErr, tone: .warning) }
            }
        }
    }

    private func rulesAndPolicyCard(palette: GeminiPalette) -> some View {
        SectionCard(
            title: lang.text(zh: "批准规则与策略", en: "Approval Rules & Policy"),
            subtitle: lang.text(zh: "自定义允许、始终允许、禁止与忽略关键词（逗号分隔）", en: "Customize allow, always-allow, deny, and ignore keywords (comma-separated)"),
            trailing: { if isDirty { InlineStatusDot(text: lang.text(zh: "有未保存更改", en: "Unsaved changes"), tone: .warning) } }
        ) {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 16) {
                    HStack(spacing: 8) {
                        Text(lang.text(zh: "辅助功能后端", en: "Backend")).font(.system(size: 12.5, weight: .medium)).foregroundStyle(palette.textSecondary)
                        StudioSegmentedControl(
                            options: BackendOption.allCases,
                            selection: Binding(get: { BackendOption(rawValue: draftConfig.backend) ?? .auto }, set: { draftConfig.backend = $0.rawValue }),
                            label: { $0.label(in: lang) }, compact: true
                        )
                    }
                    HStack(spacing: 8) {
                        Text(lang.text(zh: "轮询间隔", en: "Poll Interval")).font(.system(size: 12.5, weight: .medium)).foregroundStyle(palette.textSecondary)
                        StudioStepperControl(value: $draftConfig.interval, range: 1.0...15.0, step: 0.5, format: { String(format: "%.1fs", $0) })
                    }
                    Spacer(minLength: 0)
                }
                VStack(spacing: 0) {
                    StudioToggleRow(title: lang.text(zh: "允许删除类分组卡片", en: "Allow Delete-Labeled Groups"), isOn: $draftConfig.allowDeleteGroup)
                    Divider().overlay(palette.dividerSubtle)
                    StudioToggleRow(title: lang.text(zh: "要求绑定本机上下文", en: "Require Local Context"), isOn: $draftConfig.requireLocalContext)
                }
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 14), GridItem(.flexible(), spacing: 14)], spacing: 12) {
                    ruleField(title: lang.text(zh: "禁止自动批准黑名单", en: "Deny Blacklist"), placeholder: lang.text(zh: "删除仓库, force push, 清空", en: "delete repo, force push, wipe"), text: $draftDenyText, warning: true, palette: palette)
                    ruleField(title: lang.text(zh: "忽略按钮标签", en: "Ignore Labels"), placeholder: lang.text(zh: "了解详情, 展开", en: "learn more, expand"), text: $draftIgnoreText, palette: palette)
                    ruleField(title: lang.text(zh: "额外允许词", en: "Extra Allow Labels"), placeholder: lang.text(zh: "逗号分隔", en: "comma-separated"), text: $draftExtraAllowText, palette: palette)
                    ruleField(title: lang.text(zh: "额外始终允许词", en: "Extra Always-Allow Labels"), placeholder: lang.text(zh: "逗号分隔", en: "comma-separated"), text: $draftExtraAlwaysAllowText, palette: palette)
                }
                Divider().overlay(palette.dividerSubtle)
                HStack(spacing: 10) {
                    Text("~/.config/gemini-auto-approver/config.json").font(.system(size: 11.5, design: .monospaced)).foregroundStyle(palette.textTertiary).lineLimit(1).truncationMode(.middle)
                    Spacer()
                    Button(lang.text(zh: "重置", en: "Reset")) { syncDraft(from: store.approverConfig) }.buttonStyle(.geminiTonal).disabled(!isDirty || store.isSavingConfig)
                    Button(lang.text(zh: "保存并生效", en: "Save & Apply")) {
                        let saved = assembledDraft
                        Task {
                            await store.saveApproverConfig(saved, restartIfRunning: true)
                            if store.approverConfig == saved { syncDraft(from: store.approverConfig) }
                        }
                    }.buttonStyle(.geminiPrimary).disabled(!isDirty || store.isSavingConfig)
                }
            }
        }
    }

    private func ruleField(title: String, placeholder: String, text: Binding<String>, warning: Bool = false, palette: GeminiPalette) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 5) {
                if warning { Circle().fill(palette.warning).frame(width: 6, height: 6) }
                Text(title).font(.system(size: 12, weight: .medium)).foregroundStyle(warning ? palette.warning : palette.textSecondary)
            }
            StudioTextField(placeholder: placeholder, text: text, monospaced: true)
        }
    }

    func syncDraft(from config: ApproverConfig) {
        draftConfig = config
        draftDenyText = config.extraDeny.joined(separator: ", ")
        draftIgnoreText = config.ignoreLabels.joined(separator: ", ")
        draftExtraAllowText = config.extraAllow.joined(separator: ", ")
        draftExtraAlwaysAllowText = config.extraAlwaysAllow.joined(separator: ", ")
    }

    func parseRuleList(_ text: String) -> [String] {
        text.components(separatedBy: CharacterSet(charactersIn: ",\n，；;")).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
    }
}
