import GeminiWebCoreKit
import SwiftUI

extension ApproverWorkspaceView {
    private enum ApproverBackendOption: String, CaseIterable, Identifiable {
        case auto
        case native
        case cuaDriver = "cua-driver"

        var id: String { rawValue }

        func label(in lang: ResolvedStudioLanguage) -> String {
            switch self {
            case .auto: return lang.text(zh: "自动", en: "Auto")
            case .native: return lang.text(zh: "原生 AX", en: "Native AX")
            case .cuaDriver: return "cua-driver"
            }
        }
    }

    private var backendBinding: Binding<ApproverBackendOption> {
        Binding(
            get: { ApproverBackendOption(rawValue: draftConfig.backend) ?? .auto },
            set: { draftConfig.backend = $0.rawValue }
        )
    }

    func rulesAndPolicyCard(palette: GeminiPalette) -> some View {
        SectionCard(
            title: lang.text(zh: "批准规则与策略", en: "Approval Rules & Policy"),
            subtitle: lang.text(
                zh: "自定义允许、始终允许、禁止与忽略关键词（逗号分隔）",
                en: "Customize allow, always-allow, deny, and ignore keywords (comma-separated)"
            ),
            trailing: {
                if isDirty {
                    InlineStatusDot(
                        text: lang.text(zh: "有未保存更改", en: "Unsaved changes"),
                        tone: .warning
                    )
                }
            }
        ) {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 16) {
                    HStack(spacing: 8) {
                        Text(lang.text(zh: "辅助功能后端", en: "Backend"))
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundStyle(palette.textSecondary)
                        StudioSegmentedControl(
                            options: ApproverBackendOption.allCases,
                            selection: backendBinding,
                            label: { $0.label(in: lang) },
                            compact: true
                        )
                    }

                    HStack(spacing: 8) {
                        Text(lang.text(zh: "轮询间隔", en: "Poll Interval"))
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundStyle(palette.textSecondary)
                        StudioStepperControl(
                            value: $draftConfig.interval,
                            range: 1.0...15.0,
                            step: 0.5,
                            format: { String(format: "%.1fs", $0) }
                        )
                    }

                    Spacer(minLength: 0)
                }

                VStack(spacing: 0) {
                    StudioToggleRow(
                        title: lang.text(zh: "允许删除类分组卡片", en: "Allow Delete-Labeled Groups"),
                        isOn: $draftConfig.allowDeleteGroup
                    )
                    Divider().overlay(palette.dividerSubtle)
                    StudioToggleRow(
                        title: lang.text(zh: "要求绑定本机上下文", en: "Require Local Context"),
                        isOn: $draftConfig.requireLocalContext
                    )
                }

                LazyVGrid(
                    columns: [
                        GridItem(.flexible(), spacing: 14),
                        GridItem(.flexible(), spacing: 14),
                    ],
                    spacing: 12
                ) {
                    ruleField(
                        title: lang.text(zh: "禁止自动批准黑名单", en: "Deny Blacklist"),
                        placeholder: lang.text(zh: "删除仓库, force push, 清空", en: "delete repo, force push, wipe"),
                        text: $draftDenyText,
                        showWarningDot: true,
                        palette: palette
                    )
                    ruleField(
                        title: lang.text(zh: "忽略按钮标签", en: "Ignore Labels"),
                        placeholder: lang.text(zh: "了解详情, 展开", en: "learn more, expand"),
                        text: $draftIgnoreText,
                        palette: palette
                    )
                    ruleField(
                        title: lang.text(zh: "额外允许词", en: "Extra Allow Labels"),
                        placeholder: lang.text(zh: "逗号分隔", en: "comma-separated"),
                        text: $draftExtraAllowText,
                        palette: palette
                    )
                    ruleField(
                        title: lang.text(zh: "额外始终允许词", en: "Extra Always-Allow Labels"),
                        placeholder: lang.text(zh: "逗号分隔", en: "comma-separated"),
                        text: $draftExtraAlwaysAllowText,
                        palette: palette
                    )
                }

                Divider().overlay(palette.dividerSubtle)

                HStack(spacing: 10) {
                    Text("~/.config/gemini-auto-approver/config.json")
                        .font(.system(size: 11.5, design: .monospaced))
                        .foregroundStyle(palette.textTertiary)
                        .lineLimit(1)
                        .truncationMode(.middle)

                    Spacer()

                    Button(lang.text(zh: "重置", en: "Reset")) {
                        syncDraft(from: store.approverConfig)
                    }
                    .buttonStyle(.geminiTonal)
                    .disabled(!isDirty || store.isSavingConfig)

                    Button(lang.text(zh: "保存并生效", en: "Save & Apply")) {
                        var updated = draftConfig
                        updated.extraDeny = parseRuleList(draftDenyText)
                        updated.ignoreLabels = parseRuleList(draftIgnoreText)
                        updated.extraAllow = parseRuleList(draftExtraAllowText)
                        updated.extraAlwaysAllow = parseRuleList(draftExtraAlwaysAllowText)
                        let savedConfig = updated
                        Task {
                            await store.saveApproverConfig(savedConfig, restartIfRunning: true)
                            if store.approverConfig == savedConfig {
                                syncDraft(from: store.approverConfig)
                            }
                        }
                    }
                    .buttonStyle(.geminiPrimary)
                    .disabled(!isDirty || store.isSavingConfig)
                }
            }
        }
    }

    private func ruleField(
        title: String,
        placeholder: String,
        text: Binding<String>,
        showWarningDot: Bool = false,
        palette: GeminiPalette
    ) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 5) {
                if showWarningDot {
                    Circle()
                        .fill(palette.warning)
                        .frame(width: 6, height: 6)
                }
                Text(title)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(showWarningDot ? palette.warning : palette.textSecondary)
            }
            StudioTextField(placeholder: placeholder, text: text, monospaced: true)
        }
    }
}
