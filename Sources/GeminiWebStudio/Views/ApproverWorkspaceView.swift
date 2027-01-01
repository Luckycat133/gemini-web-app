import AppKit
import GeminiWebCoreKit
import SwiftUI

struct ApproverWorkspaceView: View {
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
        store.modules.first(where: { $0.kind == .approve }) ?? ModuleStatus(
            kind: .approve,
            binaryPath: nil,
            binaryInstalled: false,
            serviceInstalled: false,
            state: .notInstalled
        )
    }

    private var isMutatingApprove: Bool {
        store.mutatingModules.contains(.approve)
    }

    var isDirty: Bool {
        var candidate = draftConfig
        candidate.extraDeny = parseRuleList(draftDenyText)
        candidate.ignoreLabels = parseRuleList(draftIgnoreText)
        candidate.extraAllow = parseRuleList(draftExtraAllowText)
        candidate.extraAlwaysAllow = parseRuleList(draftExtraAlwaysAllowText)
        return candidate != store.approverConfig
    }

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
            .frame(maxWidth: 960, alignment: .leading)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 24)
            .padding(.top, 14)
            .padding(.bottom, 28)
        }
        .onAppear { syncDraft(from: store.approverConfig) }
        .onChange(of: store.approverConfig) { _, newValue in
            if !isDirty {
                syncDraft(from: newValue)
            }
        }
    }

    private func macAppApproverCard(palette: GeminiPalette) -> some View {
        let mod = approveModule
        return SectionCard(
            title: lang.text(zh: "Mac 应用自动批准", en: "Mac App Auto-Approver"),
            subtitle: lang.text(zh: "后台监听 Gemini.app 确认弹窗", en: "Watches Gemini.app confirmation prompts"),
            fillHeight: true,
            trailing: {
                HStack(spacing: 8) {
                    macApproverHeaderActions(mod: mod, palette: palette)
                    StatusBadge(text: badgeText(mod.state), tone: badgeTone(mod.state))
                }
            }
        ) {
            VStack(alignment: .leading, spacing: 10) {
                VStack(spacing: 0) {
                    StudioToggleRow(
                        title: lang.text(zh: "优先持久允许", en: "Prefer Persistent Allow"),
                        isOn: $draftConfig.preferPersistentAllow
                    )
                    Divider().overlay(palette.dividerSubtle)
                    StudioToggleRow(
                        title: lang.text(zh: "跨语言结构化识别（Esc / ⌘↩）", en: "Cross-Language Structured Match (Esc / ⌘↩)"),
                        isOn: $draftConfig.approveAllButtons
                    )
                    Divider().overlay(palette.dividerSubtle)
                    StudioToggleRow(
                        title: lang.text(zh: "跳过提问与选择卡片", en: "Skip Clarification Cards"),
                        isOn: $draftConfig.skipQuestions
                    )
                    Divider().overlay(palette.dividerSubtle)
                    StudioToggleRow(
                        title: lang.text(zh: "后台点击后恢复原标签页", en: "Restore Original Tab"),
                        isOn: $draftConfig.restoreTab
                    )
                }

                Spacer(minLength: 2)

                DisclosureGroup(isExpanded: $showServiceDetails) {
                    VStack(alignment: .leading, spacing: 6) {
                        detailRow(
                            label: lang.text(zh: "版本", en: "Version"),
                            value: mod.version ?? "—",
                            palette: palette
                        )
                        detailRow(
                            label: "PID",
                            value: mod.pid.map(String.init) ?? "—",
                            monospaced: true,
                            palette: palette
                        )
                        detailRow(
                            label: "LaunchAgent",
                            value: mod.serviceInstalled
                                ? (ModuleKind.approve.launchAgentLabel ?? "—")
                                : lang.text(zh: "未安装", en: "Not installed"),
                            palette: palette
                        )
                        detailRow(
                            label: lang.text(zh: "路径", en: "Binary"),
                            value: mod.binaryPath.map { ($0 as NSString).abbreviatingWithTildeInPath } ?? "—",
                            monospaced: true,
                            palette: palette
                        )
                        if mod.serviceInstalled {
                            HStack {
                                Spacer()
                                Button(lang.text(zh: "卸载服务", en: "Uninstall Service"), role: .destructive) {
                                    Task { await store.performModuleAction(.approve, action: .uninstall) }
                                }
                                .buttonStyle(.geminiDestructive)
                                .disabled(isMutatingApprove)
                            }
                            .padding(.top, 4)
                        }
                    }
                    .padding(.top, 6)
                } label: {
                    Text(lang.text(zh: "服务详情", en: "Service Details"))
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(palette.textSecondary)
                }
            }
        }
    }

    @ViewBuilder
    private func macApproverHeaderActions(mod: ModuleStatus, palette: GeminiPalette) -> some View {
        HStack(spacing: 6) {
            if isMutatingApprove {
                ProgressView().controlSize(.small)
            } else if !mod.binaryInstalled {
                Button(lang.text(zh: "安装 CLI", en: "Install CLI")) {
                    Task { await store.installModuleCLI(.approve) }
                }
                .buttonStyle(.geminiPrimaryCompact)
            } else if !mod.serviceInstalled {
                Button(lang.text(zh: "安装服务", en: "Install Service")) {
                    Task { await store.performModuleAction(.approve, action: .install) }
                }
                .buttonStyle(.geminiPrimaryCompact)
            } else if mod.state == .running {
                Button(lang.text(zh: "重启", en: "Restart")) {
                    Task { await store.performModuleAction(.approve, action: .restart) }
                }
                .buttonStyle(.geminiTonalCompact)
                Button(lang.text(zh: "停止", en: "Stop")) {
                    Task { await store.performModuleAction(.approve, action: .stop) }
                }
                .buttonStyle(.geminiTonalCompact)
            } else {
                Button(lang.text(zh: "启动", en: "Start")) {
                    Task { await store.performModuleAction(.approve, action: .start) }
                }
                .buttonStyle(.geminiPrimaryCompact)
            }
        }
    }

    private func detailRow(label: String, value: String, monospaced: Bool = false, palette: GeminiPalette) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(label)
                .font(.system(size: 11.5))
                .foregroundStyle(palette.textTertiary)
                .frame(width: 84, alignment: .leading)
            Text(value)
                .font(.system(size: 11.5, design: monospaced ? .monospaced : .default))
                .foregroundStyle(palette.textSecondary)
                .lineLimit(1)
                .truncationMode(.middle)
                .textSelection(.enabled)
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
        text.components(separatedBy: CharacterSet(charactersIn: ",\n，；;"))
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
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
