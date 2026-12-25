import AppKit
import GeminiWebCoreKit
import SwiftUI

struct SettingsView: View {
    @Bindable var store: AppStore
    @AppStorage("geminiStudioAppearance") private var appearanceRaw: String = GeminiAppearanceMode.system.rawValue
    @AppStorage("geminiStudioLanguage") private var languageRaw: String = AppLanguageMode.system.rawValue
    @State private var draftBaseURL: String = ""
    @State private var draftAPIKey: String = ""
    @State private var copiedSigningCmd: Bool = false
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.studioLang) private var lang

    private var appearanceMode: GeminiAppearanceMode {
        GeminiAppearanceMode(rawValue: appearanceRaw) ?? .system
    }

    private var languageMode: AppLanguageMode {
        AppLanguageMode(rawValue: languageRaw) ?? .system
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                GeminiPageHeader(
                    title: lang.text(zh: "设置与更新", en: "Settings & Updates"),
                    subtitle: lang.text(
                        zh: "外观与界面语言、网关控制平面连接、GitHub Releases 热更新与开机启动。",
                        en: "Appearance and language, gateway control-plane connection, GitHub Releases hot updates, and login startup."
                    )
                )

                appearanceLanguageCard
                connectionCard
                appUpdatesCard
                startupCard
            }
            .padding(.horizontal, 28)
            .padding(.top, 8)
            .padding(.bottom, 32)
        }
        .onAppear {
            draftBaseURL = store.gatewayBaseURL
            draftAPIKey = store.apiKey
            store.refreshLaunchAtLoginState()
        }
    }

    private var appearanceLanguageCard: some View {
        let palette = GeminiPalette(scheme: colorScheme)
        return SectionCard(
            title: lang.text(zh: "外观与语言", en: "Appearance & Language"),
            subtitle: lang.text(
                zh: "切换浅色/深色主题与中英文界面，实时生效且无需重启。",
                en: "Switch Light/Dark appearance and UI language live without restarting."
            )
        ) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 14) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(lang.text(zh: "外观主题", en: "Theme"))
                            .font(.system(size: 13.5, weight: .medium))
                            .foregroundStyle(palette.textPrimary)
                        Text(lang.text(zh: "默认跟随 macOS 系统外观", en: "Follows macOS system appearance by default"))
                            .font(.system(size: 12))
                            .foregroundStyle(palette.textSecondary)
                    }
                    Spacer()
                    HStack(spacing: 3) {
                        ForEach(GeminiAppearanceMode.allCases) { mode in
                            let active = appearanceMode == mode
                            Button {
                                withAnimation(.spring(response: 0.24, dampingFraction: 0.86)) {
                                    appearanceRaw = mode.rawValue
                                }
                            } label: {
                                HStack(spacing: 5) {
                                    Image(systemName: mode.symbol)
                                        .font(.system(size: 11.5))
                                    Text(mode.label(in: lang))
                                        .font(.system(size: 12, weight: active ? .medium : .regular))
                                }
                                .foregroundStyle(active ? palette.pillActiveText : palette.textSecondary)
                                .padding(.horizontal, 11)
                                .frame(height: 28)
                                .background(active ? palette.pillActive : Color.clear, in: Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(3)
                    .background(palette.surfaceElevated, in: Capsule())
                    .overlay(Capsule().strokeBorder(palette.glassStroke, lineWidth: 0.5))
                }
                .padding(.vertical, 10)

                Divider().overlay(palette.dividerSubtle)

                HStack(spacing: 14) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(lang.text(zh: "界面语言", en: "Interface Language"))
                            .font(.system(size: 13.5, weight: .medium))
                            .foregroundStyle(palette.textPrimary)
                        Text(lang.text(zh: "控制侧边栏、菜单栏与权限引导提示语言", en: "Applies across sidebar, menu bar popover, and permission guide"))
                            .font(.system(size: 12))
                            .foregroundStyle(palette.textSecondary)
                    }
                    Spacer()
                    Menu {
                        Button {
                            languageRaw = AppLanguageMode.system.rawValue
                        } label: {
                            if languageMode == .system {
                                Label(AppLanguageMode.system.displayName(in: lang), systemImage: "checkmark")
                            } else {
                                Text(AppLanguageMode.system.displayName(in: lang))
                            }
                        }
                        Divider()
                        ForEach(AppLanguageMode.allCases.filter { $0 != .system }) { mode in
                            Button {
                                languageRaw = mode.rawValue
                            } label: {
                                if languageMode == mode {
                                    Label(mode.displayName(in: lang), systemImage: "checkmark")
                                } else {
                                    Text(mode.displayName(in: lang))
                                }
                            }
                        }
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "globe")
                                .font(.system(size: 12))
                            Text(languageMode.displayName(in: lang))
                                .font(.system(size: 12.5, weight: .medium))
                            Image(systemName: "chevron.up.chevron.down")
                                .font(.system(size: 10, weight: .medium))
                                .foregroundStyle(palette.textTertiary)
                        }
                        .foregroundStyle(palette.textPrimary)
                        .padding(.horizontal, 12)
                        .frame(height: 30)
                        .background(palette.surfaceElevated, in: Capsule())
                        .overlay(Capsule().strokeBorder(palette.glassStroke, lineWidth: 0.6))
                    }
                    .menuStyle(.borderlessButton)
                    .fixedSize()
                }
                .padding(.vertical, 10)
            }
        }
    }

    private var isDraftBaseURLValid: Bool {
        AppStore.isValidGatewayURL(draftBaseURL)
    }

    private var hasUnsavedConnectionChanges: Bool {
        draftBaseURL.trimmingCharacters(in: .whitespacesAndNewlines) != store.gatewayBaseURL
            || draftAPIKey.trimmingCharacters(in: .whitespacesAndNewlines) != store.apiKey
    }

    private var currentStudioVersionFallback: String {
        if Bundle.main.bundleIdentifier == UpdateService.expectedBundleID,
           let bundleVer = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String,
           !bundleVer.isEmpty {
            return bundleVer
        }
        return "0.4.6"
    }

    private var connectionCard: some View {
        let palette = GeminiPalette(scheme: colorScheme)
        return SectionCard(
            title: lang.text(zh: "网关连接", en: "Gateway Connection"),
            subtitle: lang.text(
                zh: "连接到本地 127.0.0.1 网关或远程反向代理实例。",
                en: "Connect Studio to the local 127.0.0.1 gateway or a remote reverse-proxied instance."
            )
        ) {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 14) {
                    Text(lang.text(zh: "网关地址", en: "Gateway URL"))
                        .font(.system(size: 13.5, weight: .medium))
                        .foregroundStyle(palette.textSecondary)
                        .frame(width: 96, alignment: .leading)
                    TextField("http://127.0.0.1:18090", text: $draftBaseURL)
                        .textFieldStyle(.plain)
                        .font(.system(size: 13.5, design: .monospaced))
                        .padding(.horizontal, 14)
                        .padding(.vertical, 9)
                        .background(palette.surfaceElevated, in: Capsule())
                        .overlay(Capsule().strokeBorder(palette.glassStroke, lineWidth: 0.6))
                }
                HStack(spacing: 14) {
                    Text(lang.text(zh: "API 密钥", en: "API Key"))
                        .font(.system(size: 13.5, weight: .medium))
                        .foregroundStyle(palette.textSecondary)
                        .frame(width: 96, alignment: .leading)
                    SecureField(
                        lang.text(
                            zh: "可选（仅在配置 GEMINI_GATEWAY_API_KEY 时需要）",
                            en: "Optional (when GEMINI_GATEWAY_API_KEY is set)"
                        ),
                        text: $draftAPIKey
                    )
                    .textFieldStyle(.plain)
                    .font(.system(size: 13.5))
                    .padding(.horizontal, 14)
                    .padding(.vertical, 9)
                    .background(palette.surfaceElevated, in: Capsule())
                    .overlay(Capsule().strokeBorder(palette.glassStroke, lineWidth: 0.6))
                }
                HStack(spacing: 10) {
                    if !isDraftBaseURLValid {
                        Text(
                            lang.text(
                                zh: "地址必须以 http:// 或 https:// 开头并包含有效主机名",
                                en: "URL must start with http:// or https:// and include a valid host"
                            )
                        )
                        .font(.system(size: 11.5))
                        .foregroundStyle(palette.warning)
                    }
                    Spacer()
                    Button {
                        if hasUnsavedConnectionChanges && isDraftBaseURLValid {
                            store.gatewayBaseURL = draftBaseURL.trimmingCharacters(in: .whitespacesAndNewlines)
                            store.apiKey = draftAPIKey.trimmingCharacters(in: .whitespacesAndNewlines)
                        }
                        Task { await store.testGatewayConnection(lang: lang) }
                    } label: {
                        if store.isTestingGateway {
                            HStack(spacing: 6) {
                                ProgressView().controlSize(.small)
                                Text(lang.text(zh: "检测中…", en: "Testing…"))
                            }
                        } else {
                            Label(lang.text(zh: "测试连通性", en: "Test Gateway"), systemImage: "waveform.path.ecg")
                        }
                    }
                    .buttonStyle(.geminiTonal)
                    .disabled(store.isTestingGateway || !isDraftBaseURLValid)

                    Button(lang.text(zh: "保存并应用", en: "Save & Apply")) {
                        store.gatewayBaseURL = draftBaseURL.trimmingCharacters(in: .whitespacesAndNewlines)
                        store.apiKey = draftAPIKey.trimmingCharacters(in: .whitespacesAndNewlines)
                        Task { await store.refreshAll() }
                    }
                    .buttonStyle(.geminiPrimary)
                    .disabled(!isDraftBaseURLValid)
                }
            }
        }
    }

    private var appUpdatesCard: some View {
        let palette = GeminiPalette(scheme: colorScheme)
        let upd = store.updateStatus
        let signing = upd?.signing
        let hasBinaryRelease = upd?.canHotUpdateBinary == true
        let hasUpdate = upd?.hasEffectiveUpdate == true
        let isExactSameRelease = upd?.isExactSameRelease == true
        let isNewerThanPublishedRelease = upd?.isNewerThanPublishedRelease == true

        return SectionCard(
            title: lang.text(zh: "软件更新与代码签名", en: "Software Updates & Code Signing"),
            subtitle: hasBinaryRelease
                ? lang.text(
                    zh: "从 GitHub Releases 下载已签名版本（SHA-256 校验）并秒级热替换，无需重新编译。",
                    en: "Downloads signed GitHub Releases (SHA-256 verified) and swaps the app in seconds — no Xcode build required."
                )
                : lang.text(
                    zh: "优先检查 GitHub Releases，若尚无预编译版本则回退到源码重建。",
                    en: "Checks GitHub Releases first and falls back to source rebuilds when no release binary is published yet."
                ),
            trailing: {
                HStack(spacing: 8) {
                    Button {
                        Task { await store.checkForUpdates(silent: false) }
                    } label: {
                        if store.isCheckingUpdates {
                            ProgressView().controlSize(.small)
                        } else {
                            Label(lang.text(zh: "检查更新", en: "Check Updates"), systemImage: "arrow.triangle.2.circlepath")
                        }
                    }
                    .buttonStyle(.geminiTonal)
                    .disabled(store.isCheckingUpdates || store.isUpdatingApp)

                    if hasUpdate {
                        Button {
                            Task {
                                let shouldTerminate = await store.installUpdateAndRelaunch(preferReleaseBinary: hasBinaryRelease)
                                if shouldTerminate { NSApp.terminate(nil) }
                            }
                        } label: {
                            if store.isUpdatingApp {
                                ProgressView().controlSize(.small)
                            } else {
                                Label(
                                    hasBinaryRelease
                                        ? lang.text(zh: "热更新 \(upd?.latestTag ?? "")", en: "Hot Update \(upd?.latestTag ?? "")")
                                        : lang.text(zh: "更新并重启", en: "Update & Relaunch"),
                                    systemImage: "arrow.down.circle"
                                )
                            }
                        }
                        .buttonStyle(.geminiPrimary)
                        .disabled(store.isUpdatingApp)
                    } else if isExactSameRelease && hasBinaryRelease {
                        Button {
                            Task {
                                let shouldTerminate = await store.installUpdateAndRelaunch(preferReleaseBinary: true)
                                if shouldTerminate { NSApp.terminate(nil) }
                            }
                        } label: {
                            if store.isUpdatingApp {
                                ProgressView().controlSize(.small)
                            } else {
                                Label(lang.text(zh: "重新安装", en: "Reinstall"), systemImage: "arrow.clockwise")
                            }
                        }
                        .buttonStyle(.geminiTonal)
                        .disabled(store.isUpdatingApp)
                    } else if isNewerThanPublishedRelease {
                        StatusBadge(text: lang.text(zh: "已是最新", en: "Up to Date"), tone: .positive)
                    } else if !hasBinaryRelease {
                        Button {
                            Task {
                                let shouldTerminate = await store.installUpdateAndRelaunch(preferReleaseBinary: false)
                                if shouldTerminate { NSApp.terminate(nil) }
                            }
                        } label: {
                            if store.isUpdatingApp {
                                ProgressView().controlSize(.small)
                            } else {
                                Label(lang.text(zh: "从源码重建", en: "Rebuild from Source"), systemImage: "arrow.down.circle")
                            }
                        }
                        .buttonStyle(.geminiPrimary)
                        .disabled(store.isUpdatingApp)
                    }
                }
            }
        ) {
            VStack(alignment: .leading, spacing: 0) {
                flatStatusRow(
                    title: hasUpdate
                        ? (hasBinaryRelease
                            ? lang.text(zh: "发现新版本 \(upd?.latestTag ?? "")", en: "New Release \(upd?.latestTag ?? "") Available")
                            : lang.text(zh: "发现新更新（落后 \(upd?.commitsBehind ?? 0) 个提交）", en: "Update Available (\(upd?.commitsBehind ?? 0) new commits)"))
                        : lang.text(
                            zh: "当前版本 \(upd?.currentVersion ?? currentStudioVersionFallback)",
                            en: "Version \(upd?.currentVersion ?? currentStudioVersionFallback)"
                        )
                            + (upd?.currentCommit.map { " (\($0))" } ?? ""),
                    detail: {
                        if let err = upd?.errorMessage { return err }
                        if let u = upd, hasUpdate {
                            var parts: [String] = []
                            if let summary = u.latestSummary, !summary.isEmpty { parts.append(summary) }
                            if let sz = u.releaseAssetSize { parts.append(Formatters.bytes(sz)) }
                            if u.releaseChecksumURL != nil {
                                parts.append(lang.text(zh: "已通过 SHA-256 校验", en: "SHA-256 verified"))
                            }
                            return parts.isEmpty
                                ? lang.text(zh: "准备就绪，可立即下载并重启。", en: "Ready to download and relaunch.")
                                : parts.joined(separator: " · ")
                        }
                        if isNewerThanPublishedRelease, let tag = upd?.latestTag {
                            return lang.text(
                                zh: "当前运行构建高于已发布的 GitHub Releases 版本 \(tag)，无需降级。",
                                en: "Running build is newer than the latest published GitHub Release \(tag)."
                            )
                        }
                        if let tag = upd?.latestTag, hasBinaryRelease {
                            return lang.text(zh: "已是 GitHub Releases 最新版本 \(tag)", en: "Up to date with GitHub Releases \(tag)")
                        }
                        return lang.text(
                            zh: "已是最新 · 已核对 GitHub Releases 与 origin/main",
                            en: "Up to date · Checked against GitHub Releases & origin/main"
                        )
                    }(),
                    tone: upd?.errorMessage != nil ? .warning : (hasUpdate ? .accent : .positive),
                    palette: palette
                )

                if let notes = upd?.releaseNotes, !notes.isEmpty, hasUpdate {
                    Divider().overlay(palette.dividerSubtle)
                    Text(notes)
                        .font(.system(size: 12.5))
                        .foregroundStyle(palette.textSecondary)
                        .lineLimit(5)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.vertical, 10)
                }

                if store.isUpdatingApp, let stage = store.updateStageText {
                    Divider().overlay(palette.dividerSubtle)
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text(stage)
                                .font(.system(size: 12.5, weight: .medium))
                                .foregroundStyle(palette.textPrimary)
                            Spacer()
                            if let prog = store.updateProgress {
                                Text("\(Int(prog * 100))%")
                                    .font(.system(size: 12, weight: .medium))
                                    .monospacedDigit()
                                    .foregroundStyle(palette.blue)
                            }
                        }
                        GeometryReader { geo in
                            let fraction = max(0.05, min(1.0, store.updateProgress ?? 0.2))
                            ZStack(alignment: .leading) {
                                Capsule().fill(palette.surfaceChip)
                                Capsule()
                                    .fill(palette.blue)
                                    .frame(width: geo.size.width * fraction)
                                    .animation(.spring(response: 0.3, dampingFraction: 0.85), value: fraction)
                            }
                        }
                        .frame(height: 6)
                    }
                    .padding(.vertical, 12)
                }

                Divider().overlay(palette.dividerSubtle)

                let trustedAuthority = signing?.authority ?? lang.text(zh: "受信任证书", en: "Trusted")
                flatStatusRow(
                    title: (signing?.isStableSigned == true)
                        ? lang.text(zh: "持久化代码签名已启用", en: "Persistent Code Signing Active")
                        : lang.text(zh: "临时签名（更新后权限会重置）", en: "Ad-hoc Signed (Permissions Reset on Update)"),
                    detail: (signing?.isStableSigned == true)
                        ? lang.text(
                            zh: "证书：\(trustedAuthority)。后续热更新将自动复用该身份，macOS 会永久保留辅助功能与完全磁盘访问权限。",
                            en: "Certificate: \(trustedAuthority). Future hot updates re-sign with this identity so macOS preserves permissions."
                        )
                        : lang.text(
                            zh: "在 gemini-web-app 中运行一次 ./scripts/setup_local_signing_cert.sh，此后热更新将自动复用该证书。",
                            en: "Run ./scripts/setup_local_signing_cert.sh once in gemini-web-app so future updates preserve permissions."
                        ),
                    tone: (signing?.isStableSigned == true) ? .positive : .neutral,
                    palette: palette
                )

                if signing?.isStableSigned != true {
                    let repoPath = upd?.repoPath ?? "~/Documents/DevProjects/gemini-web-app"
                    let setupCmd = "cd \"\(repoPath)\" && ./scripts/setup_local_signing_cert.sh && ./scripts/bundle_app.sh --install"
                    HStack(spacing: 10) {
                        Button {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(setupCmd, forType: .string)
                            copiedSigningCmd = true
                            Task {
                                try? await Task.sleep(for: .seconds(1.8))
                                copiedSigningCmd = false
                            }
                        } label: {
                            Label(
                                copiedSigningCmd
                                    ? lang.text(zh: "已复制命令", en: "Copied Command")
                                    : lang.text(zh: "复制签名配置命令", en: "Copy Signing Setup Command"),
                                systemImage: copiedSigningCmd ? "checkmark" : "doc.on.doc"
                            )
                        }
                        .buttonStyle(.geminiTonalCompact)

                        Button {
                            openTerminalWithCommand(setupCmd)
                        } label: {
                            Label(lang.text(zh: "在终端中运行配置", en: "Run Setup in Terminal"), systemImage: "terminal")
                        }
                        .buttonStyle(.geminiGhost)
                    }
                    .padding(.top, 8)
                }

                if let pageStr = upd?.releasePageURL, let pageURL = URL(string: pageStr) {
                    HStack(spacing: 10) {
                        Button(lang.text(zh: "在 GitHub Releases 查看", en: "View on GitHub Releases")) {
                            NSWorkspace.shared.open(pageURL)
                        }
                        .buttonStyle(.geminiGhost)

                        if hasBinaryRelease {
                            Button(lang.text(zh: "从源码重建", en: "Rebuild from Source")) {
                                Task {
                                    let shouldTerminate = await store.installUpdateAndRelaunch(preferReleaseBinary: false)
                                    if shouldTerminate { NSApp.terminate(nil) }
                                }
                            }
                            .buttonStyle(.geminiTonalCompact)
                            .disabled(store.isUpdatingApp)
                        }
                    }
                    .padding(.top, 10)
                }
            }
        }
    }

    private var startupCard: some View {
        let palette = GeminiPalette(scheme: colorScheme)
        return SectionCard(
            title: lang.text(zh: "系统启动", en: "Startup"),
            subtitle: lang.text(
                zh: "配置 Gemini Web Studio 随 macOS 登录自动启动。",
                en: "Configure Gemini Web Studio to launch automatically when you sign in."
            )
        ) {
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(lang.text(zh: "开机自动启动 Studio", en: "Launch Studio at Login"))
                        .font(.system(size: 13.5, weight: .medium))
                        .foregroundStyle(palette.textPrimary)
                    Text(
                        lang.text(
                            zh: "重启后自动在菜单栏就绪，保持本地网关与模块监控在线。",
                            en: "Keeps Studio ready in the menu bar after reboot for gateway and module monitoring."
                        )
                    )
                    .font(.system(size: 12))
                    .foregroundStyle(palette.textSecondary)
                }
                Spacer()
                Toggle(
                    "",
                    isOn: Binding(
                        get: { store.launchAtLoginEnabled },
                        set: { newValue in
                            store.setLaunchAtLogin(newValue, lang: lang)
                        }
                    )
                )
                .toggleStyle(.switch)
                .labelsHidden()
            }
            .padding(.vertical, 6)
        }
    }

    private func flatStatusRow(
        title: String,
        detail: String,
        tone: StatusTone,
        palette: GeminiPalette
    ) -> some View {
        let (symbol, color): (String, Color) = switch tone {
        case .positive: ("checkmark.circle.fill", palette.positive)
        case .warning: ("exclamationmark.circle.fill", palette.warning)
        case .negative: ("xmark.circle.fill", palette.negative)
        case .accent: ("arrow.up.circle.fill", palette.blue)
        case .neutral: ("circle.dashed", palette.textTertiary)
        }
        return HStack(alignment: .top, spacing: 10) {
            Image(systemName: symbol)
                .font(.system(size: 14))
                .foregroundStyle(color)
                .padding(.top, 1)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(palette.textPrimary)
                Text(detail)
                    .font(.system(size: 12))
                    .foregroundStyle(palette.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 10)
    }

    private func openTerminalWithCommand(_ command: String) {
        let escaped = command.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
        let script = """
        tell application "Terminal"
            activate
            do script "\(escaped)"
        end tell
        """
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        proc.arguments = ["-e", script]
        do {
            try proc.run()
        } catch {
            store.lastError = lang.text(
                zh: "无法打开终端执行签名配置：\(error.localizedDescription)",
                en: "Failed to launch Terminal for signing setup: \(error.localizedDescription)"
            )
        }
    }
}
