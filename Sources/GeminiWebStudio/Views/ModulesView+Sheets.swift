import AppKit
import GeminiWebCoreKit
import SwiftUI

private let mcpRegisteredDetailRegex = try? NSRegularExpression(
    pattern: #"^Registered in (\d+) of (\d+) detected MCP client\(s\)$"#
)

extension ModulesView {
    func openApproverRuleEditor() {
        let cfg = store.approverConfig
        draftApproverConfig = cfg
        draftDenyText = cfg.extraDeny.joined(separator: ", ")
        draftIgnoreText = cfg.ignoreLabels.joined(separator: ", ")
        draftExtraAllowText = cfg.extraAllow.joined(separator: ", ")
        draftExtraAlwaysAllowText = cfg.extraAlwaysAllow.joined(separator: ", ")
        showApproverSheet = true
    }

    private func parseRuleList(_ text: String) -> [String] {
        text.components(separatedBy: CharacterSet(charactersIn: ",\n，；;"))
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    var approverConfigSheet: some View {
        let palette = GeminiPalette(scheme: colorScheme)
        return VStack(alignment: .leading, spacing: 16) {
            Text(lang.text(zh: "自动批准器规则与配置", en: "Auto-Approver Rules & Configuration"))
                .font(.system(size: 20, weight: .light))
                .foregroundStyle(palette.textPrimary)
            Text(
                lang.text(
                    zh: "原子写入至 ~/.config/gemini-auto-approver/config.json",
                    en: "Saved atomically to ~/.config/gemini-auto-approver/config.json"
                )
            )
            .font(.system(size: 12.5))
            .foregroundStyle(palette.textSecondary)

            Form {
                Section(lang.text(zh: "运行参数", en: "Runtime")) {
                    Picker(lang.text(zh: "辅助功能后端", en: "Accessibility Backend"), selection: $draftApproverConfig.backend) {
                        Text(lang.text(zh: "自动（已授权时用原生，否则用 cua-driver）", en: "Auto (Native when trusted, else cua-driver)")).tag("auto")
                        Text(lang.text(zh: "原生 macOS AX（最快，<1s）", en: "Native macOS AX (fastest, <1s)")).tag("native")
                        Text("cua-driver").tag("cua-driver")
                    }

                    HStack {
                        Text(lang.text(zh: "轮询间隔", en: "Poll Interval"))
                        Slider(value: $draftApproverConfig.interval, in: 1.0...15.0, step: 0.5)
                            .tint(palette.blue)
                        Text(String(format: "%.1fs", draftApproverConfig.interval))
                            .monospacedDigit()
                            .frame(width: 42, alignment: .trailing)
                    }
                }

                Section(lang.text(zh: "分类开关", en: "Category Toggles")) {
                    Toggle(
                        lang.text(zh: "优先持久允许", en: "Prefer Persistent Allow"),
                        isOn: $draftApproverConfig.preferPersistentAllow
                    )
                    Toggle(
                        lang.text(zh: "跨语言结构化自动批准（Esc / ⌘↩ 通用识别）", en: "Cross-Language Structured Auto-Approve (Esc / ⌘↩)"),
                        isOn: $draftApproverConfig.approveAllButtons
                    )
                    Toggle(
                        lang.text(zh: "跳过提问 / 选择卡片", en: "Skip Clarification / Question Cards"),
                        isOn: $draftApproverConfig.skipQuestions
                    )
                    Toggle(
                        lang.text(zh: "允许删除类分组卡片", en: "Allow Cards Inside Delete-Labeled Groups"),
                        isOn: $draftApproverConfig.allowDeleteGroup
                    )
                    Toggle(
                        lang.text(zh: "要求绑定本机上下文", en: "Require Local-Machine Context Binding"),
                        isOn: $draftApproverConfig.requireLocalContext
                    )
                    Toggle(
                        lang.text(zh: "后台点击后恢复原标签页", en: "Restore Original Tab After Background Click"),
                        isOn: $draftApproverConfig.restoreTab
                    )
                }

                Section(lang.text(zh: "允许 / 拒绝 / 忽略规则", en: "Allow / Deny / Ignore Rules")) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(lang.text(zh: "禁止自动批准黑名单（含这些标签绝不批准）", en: "Deny Blacklist (never approve matching labels)"))
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(palette.warning)
                        StudioTextField(
                            placeholder: lang.text(zh: "删除仓库, force push, 清空", en: "delete repo, force push, wipe"),
                            text: $draftDenyText,
                            monospaced: true
                        )
                    }

                    VStack(alignment: .leading, spacing: 4) {
                        Text(lang.text(zh: "忽略按钮标签", en: "Ignore Button Labels"))
                            .font(.system(size: 12, weight: .medium))
                        StudioTextField(
                            placeholder: lang.text(zh: "了解详情, 展开", en: "learn more, expand"),
                            text: $draftIgnoreText,
                            monospaced: true
                        )
                    }

                    VStack(alignment: .leading, spacing: 4) {
                        Text(lang.text(zh: "自定义允许按钮", en: "Custom Allow Labels"))
                            .font(.system(size: 12, weight: .medium))
                        StudioTextField(
                            placeholder: lang.text(zh: "额外允许词（逗号分隔）", en: "Extra allow labels (comma-separated)"),
                            text: $draftExtraAllowText,
                            monospaced: true
                        )
                    }

                    VStack(alignment: .leading, spacing: 4) {
                        Text(lang.text(zh: "自定义始终允许按钮", en: "Custom Always-Allow Labels"))
                            .font(.system(size: 12, weight: .medium))
                        StudioTextField(
                            placeholder: lang.text(zh: "额外始终允许词（逗号分隔）", en: "Extra always-allow labels (comma-separated)"),
                            text: $draftExtraAlwaysAllowText,
                            monospaced: true
                        )
                    }
                }
            }
            .formStyle(.grouped)
            .scrollContentBackground(.hidden)
            .background(palette.surfaceElevated, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(palette.cardBorderGradient, lineWidth: 0.75)
            )

            HStack {
                Spacer()
                Button(lang.text(zh: "取消", en: "Cancel")) { showApproverSheet = false }
                    .buttonStyle(.geminiTonal)
                    .keyboardShortcut(.cancelAction)
                Button(lang.text(zh: "保存并重启批准器", en: "Save & Restart Approver")) {
                    var updated = draftApproverConfig
                    updated.extraDeny = parseRuleList(draftDenyText)
                    updated.ignoreLabels = parseRuleList(draftIgnoreText)
                    updated.extraAllow = parseRuleList(draftExtraAllowText)
                    updated.extraAlwaysAllow = parseRuleList(draftExtraAlwaysAllowText)
                    showApproverSheet = false
                    Task { await store.saveApproverConfig(updated, restartIfRunning: true) }
                }
                .buttonStyle(.geminiPrimary)
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(24)
        .frame(width: 580, height: 640)
        .background(palette.canvas)
    }

    var mcpSnippetSheet: some View {
        let palette = GeminiPalette(scheme: colorScheme)
        let snippet = store.mcpConfigSnippet()
        return VStack(alignment: .leading, spacing: 14) {
            Text(lang.text(zh: "MCP 客户端配置", en: "MCP Client Configuration"))
                .font(.system(size: 20, weight: .light))
                .foregroundStyle(palette.textPrimary)
            Text(
                lang.text(
                    zh: "将以下片段添加到你的 MCP 客户端配置中（Claude Code、Claude Desktop、Antigravity、Codex、Cursor 或 Zed）：",
                    en: "Add this block to your MCP client configuration (Claude Code, Claude Desktop, Antigravity, Codex, Cursor, or Zed):"
                )
            )
            .font(.system(size: 13))
            .foregroundStyle(palette.textSecondary)

            ScrollView {
                Text(snippet)
                    .font(.system(.caption, design: .monospaced))
                    .foregroundStyle(palette.textPrimary)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(16)
            }
            .background(palette.surfaceElevated, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(palette.cardBorderGradient, lineWidth: 0.75)
            )

            HStack {
                Button {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(snippet, forType: .string)
                    copiedMCPSnippet = true
                    copyResetTask?.cancel()
                    copyResetTask = Task {
                        try? await Task.sleep(for: .seconds(1.5))
                        guard !Task.isCancelled else { return }
                        copiedMCPSnippet = false
                    }
                } label: {
                    Label(
                        copiedMCPSnippet
                            ? lang.text(zh: "已复制", en: "Copied")
                            : lang.text(zh: "复制 JSON", en: "Copy JSON"),
                        systemImage: copiedMCPSnippet ? "checkmark" : "doc.on.doc"
                    )
                }
                .buttonStyle(.geminiPrimary)
                Spacer()
                Button(lang.text(zh: "关闭", en: "Close")) { showMCPSheet = false }
                    .buttonStyle(.geminiTonal)
                    .keyboardShortcut(.cancelAction)
            }
        }
        .padding(24)
        .frame(width: 520, height: 360)
        .background(palette.canvas)
    }

    func localizeModuleDetail(_ detail: String) -> String {
        guard lang != .en else { return detail }
        if detail == "Managed by launchd (KeepAlive)" {
            return lang.text(zh: "由 launchd 托管（KeepAlive 自动保活）", en: detail)
        }
        if detail == "LaunchAgent installed but currently stopped" {
            return lang.text(zh: "LaunchAgent 已安装，当前已停止", en: detail)
        }
        if detail == "Binary ready — click Install Service to enable background LaunchAgent" {
            return lang.text(zh: "可执行文件已就绪 — 点击「安装服务」启用后台 LaunchAgent", en: detail)
        }
        if detail == "Install gemini-web-mcp CLI into ~/.local/bin first" {
            return lang.text(zh: "请先将 gemini-web-mcp CLI 安装到 ~/.local/bin", en: detail)
        }
        if detail.hasPrefix("CLI binary not found at ") {
            let path = String(detail.dropFirst("CLI binary not found at ".count))
            return lang.text(zh: "未在 \(path) 找到 CLI 可执行文件", en: detail)
        }
        if let regex = mcpRegisteredDetailRegex,
           let match = regex.firstMatch(in: detail, range: NSRange(detail.startIndex..., in: detail)),
           let registeredRange = Range(match.range(at: 1), in: detail),
           let totalRange = Range(match.range(at: 2), in: detail) {
            let registered = String(detail[registeredRange])
            let total = totalRange.isEmpty ? "0" : String(detail[totalRange])
            return lang.text(zh: "已在 \(total) 个已检测 MCP 客户端中注册 \(registered) 个", en: detail)
        }
        return lang.text(zh: detail, en: detail)
    }

    func moduleTitle(_ kind: ModuleKind) -> String {
        switch kind {
        case .api: return lang.text(zh: "API 网关", en: "API Gateway")
        case .mcp: return lang.text(zh: "MCP 服务", en: "MCP Server")
        case .approve: return lang.text(zh: "自动批准器（Mac 应用 + 网页任务）", en: "Unified Auto-Approver (Mac + Web)")
        }
    }

    func moduleSubtitle(_ kind: ModuleKind) -> String {
        switch kind {
        case .api:
            return lang.text(
                zh: "本地 Anthropic 与 OpenAI 兼容 HTTP API（\(store.gatewayBaseURL)）",
                en: "Local Anthropic & OpenAI HTTP API (\(store.gatewayBaseURL))"
            )
        case .mcp:
            return lang.text(zh: "Model Context Protocol 服务与按客户端选择注册", en: "Model Context Protocol server & per-client registration")
        case .approve:
            return lang.text(
                zh: "后台监听 Gemini.app 确认卡片，并隔离管理网页对话任务自动批准。",
                en: "Watches Gemini.app confirmation cards and manages isolated web task auto-approval."
            )
        }
    }

    func badgeText(_ state: ModuleInstallState) -> String {
        switch state {
        case .running: return lang.text(zh: "运行中", en: "Running")
        case .stopped: return lang.text(zh: "已停止", en: "Stopped")
        case .configured: return lang.text(zh: "就绪 (stdio)", en: "Ready (stdio)")
        case .notInstalled: return lang.text(zh: "未安装", en: "Not Installed")
        }
    }

    func badgeTone(_ state: ModuleInstallState) -> StatusTone {
        switch state {
        case .running: return .positive
        case .configured: return .accent
        case .stopped: return .warning
        case .notInstalled: return .neutral
        }
    }
}
