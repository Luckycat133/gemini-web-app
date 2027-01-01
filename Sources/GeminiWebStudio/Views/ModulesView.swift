import AppKit
import GeminiWebCoreKit
import SwiftUI

struct ModulesView: View {
    @Bindable var store: AppStore
    var scope: ModuleKind? = nil
    var embeddedInWorkspace: Bool = false
    let openScheduler: () -> Void
    let openRequests: (() -> Void)?
    var openMCPMonitor: (() -> Void)? = nil

    init(
        store: AppStore,
        scope: ModuleKind? = nil,
        embeddedInWorkspace: Bool = false,
        openScheduler: @escaping () -> Void,
        openRequests: (() -> Void)? = nil,
        openMCPMonitor: (() -> Void)? = nil
    ) {
        self.store = store
        self.scope = scope
        self.embeddedInWorkspace = embeddedInWorkspace
        self.openScheduler = openScheduler
        self.openRequests = openRequests
        self.openMCPMonitor = openMCPMonitor
    }

    @State var showApproverSheet = false
    @State var draftApproverConfig = ApproverConfig()
    @State var draftDenyText = ""
    @State var draftIgnoreText = ""
    @State var draftExtraAllowText = ""
    @State var draftExtraAlwaysAllowText = ""

    @State var customMCPPath = ""
    @State var showUninstalledMCPClients = false
    @State var showMCPSheet = false
    @State var copiedMCPSnippet = false
    @State var copyResetTask: Task<Void, Never>? = nil

    @Environment(\.colorScheme) var colorScheme
    @Environment(\.studioLang) var lang

    var body: some View {
        let kinds = scope.map { [$0] } ?? ModuleKind.allCases
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if scope == nil && !embeddedInWorkspace {
                    GeminiPageHeader(
                        title: lang.text(zh: "模块", en: "Modules")
                    )
                }

                ForEach(kinds) { kind in
                    let status = store.modules.first(where: { $0.kind == kind }) ?? ModuleStatus(
                        kind: kind,
                        binaryPath: nil,
                        binaryInstalled: false,
                        serviceInstalled: false,
                        state: .notInstalled
                    )
                    moduleCard(status)
                }
            }
            .frame(maxWidth: 960, alignment: .leading)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 28)
            .padding(.top, (scope != nil || embeddedInWorkspace) ? 4 : 8)
            .padding(.bottom, 32)
        }
        .sheet(isPresented: $showApproverSheet) {
            approverConfigSheet
        }
        .sheet(isPresented: $showMCPSheet) {
            mcpSnippetSheet
        }
    }

    private func moduleCard(_ mod: ModuleStatus) -> some View {
        let palette = GeminiPalette(scheme: colorScheme)
        let isBusy = store.mutatingModules.contains(mod.kind)
        return SectionCard(
            title: moduleTitle(mod.kind),
            subtitle: moduleSubtitle(mod.kind),
            trailing: {
                StatusBadge(text: badgeText(mod.state), tone: badgeTone(mod.state))
            }
        ) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 8) {
                    if let version = mod.version, !version.isEmpty {
                        Text(lang.text(zh: "版本 \(version)", en: "Version \(version)"))
                    }
                    if let pid = mod.pid {
                        Text("PID \(String(pid))")
                            .monospacedDigit()
                    }
                    if let label = mod.kind.launchAgentLabel {
                        Text(
                            mod.serviceInstalled
                                ? label
                                : lang.text(zh: "LaunchAgent 未安装", en: "LaunchAgent not installed")
                        )
                    }
                }
                .font(.system(size: 12))
                .foregroundStyle(palette.textSecondary)

                Text(mod.binaryPath.map { ($0 as NSString).abbreviatingWithTildeInPath } ?? lang.text(zh: "未在 ~/.local/bin 中找到可执行文件", en: "Binary not found in ~/.local/bin"))
                    .font(.system(size: 11.5, design: .monospaced))
                    .foregroundStyle(palette.textTertiary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .textSelection(.enabled)

                if let detail = mod.detail, !detail.isEmpty {
                    Text(localizeModuleDetail(detail))
                        .font(.system(size: 12.5))
                        .foregroundStyle(palette.textSecondary)
                }

                if mod.kind == .mcp {
                    mcpSelectiveClientsSection(palette: palette, isBusy: isBusy)
                }

                if mod.kind == .approve {
                    unifiedWebTaskApproverSubsection(palette: palette)
                }

                Divider().overlay(palette.dividerSubtle)

                moduleActionRow(mod: mod, isBusy: isBusy, palette: palette)
            }
        }
    }

    private func moduleActionRow(mod: ModuleStatus, isBusy: Bool, palette: GeminiPalette) -> some View {
        HStack(spacing: 10) {
            if isBusy {
                ProgressView().controlSize(.small)
                Text(lang.text(zh: "正在执行操作…", en: "Applying action…"))
                    .font(.system(size: 12.5))
                    .foregroundStyle(palette.textSecondary)
            } else if !mod.binaryInstalled {
                Button {
                    Task { await store.installModuleCLI(mod.kind) }
                } label: {
                    Label(
                        lang.text(
                            zh: "安装 \(moduleTitle(mod.kind)) CLI",
                            en: "Install \(moduleTitle(mod.kind)) CLI"
                        ),
                        systemImage: "arrow.down.circle"
                    )
                }
                .buttonStyle(.geminiPrimary)

                if mod.kind == .mcp {
                    Button(lang.text(zh: "查看 JSON 片段", en: "View JSON Snippet")) {
                        showMCPSheet = true
                    }
                    .buttonStyle(.geminiGhost)
                }
            } else if mod.kind == .mcp {
                Button(lang.text(zh: "查看 JSON 片段", en: "View JSON Snippet")) {
                    showMCPSheet = true
                }
                .buttonStyle(.geminiTonal)
                if scope != .mcp, let openMCPMonitor {
                    Spacer()
                    Button(lang.text(zh: "查看监控", en: "Open Monitor"), action: openMCPMonitor)
                        .buttonStyle(.geminiTonal)
                }
            } else {
                if !mod.serviceInstalled {
                    Button(lang.text(zh: "安装服务", en: "Install Service")) {
                        Task { await store.performModuleAction(mod.kind, action: .install) }
                    }
                    .buttonStyle(.geminiPrimary)
                } else {
                    if mod.state == .running {
                        Button(lang.text(zh: "重启", en: "Restart")) {
                            Task { await store.performModuleAction(mod.kind, action: .restart) }
                        }
                        .buttonStyle(.geminiPrimary)

                        Button(lang.text(zh: "停止", en: "Stop")) {
                            Task { await store.performModuleAction(mod.kind, action: .stop) }
                        }
                        .buttonStyle(.geminiTonal)
                    } else {
                        Button(lang.text(zh: "启动", en: "Start")) {
                            Task { await store.performModuleAction(mod.kind, action: .start) }
                        }
                        .buttonStyle(.geminiPrimary)
                    }

                    Button(lang.text(zh: "卸载", en: "Uninstall"), role: .destructive) {
                        Task { await store.performModuleAction(mod.kind, action: .uninstall) }
                    }
                    .buttonStyle(.geminiDestructive)
                }

                Spacer()

                if mod.kind == .api {
                    if let openRequests {
                        Button(lang.text(zh: "请求记录", en: "Requests"), action: openRequests)
                            .buttonStyle(.geminiTonal)
                    }
                    Button(lang.text(zh: "调度设置", en: "Scheduler Settings"), action: openScheduler)
                        .buttonStyle(.geminiTonal)
                } else if mod.kind == .approve {
                    Button(lang.text(zh: "配置允许/拒绝规则", en: "Configure Allow/Deny Rules")) {
                        openApproverRuleEditor()
                    }
                    .buttonStyle(.geminiTonal)
                }
            }
        }
    }
}
