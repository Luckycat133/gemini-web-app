import AppKit
import GeminiWebCoreKit
import SwiftUI

struct PermissionsView: View {
    @Bindable var store: AppStore
    @State private var draftBaseURL: String = ""
    @State private var draftAPIKey: String = ""
    @State private var copiedSigningCmd: Bool = false
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.studioLang) private var lang

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                GeminiPageHeader(
                    title: lang.text(zh: "更新与权限", en: "Updates & Permissions"),
                    subtitle: lang.text(
                        zh: "一键 GitHub Releases 热更新、持久化本地签名与 macOS 会话权限管理。",
                        en: "One-click GitHub Releases hot updates, persistent local signing, and macOS session auth."
                    )
                )

                appUpdatesCard
                macOSPermissionsOverviewCard
                cookieAuthCard
                accessibilityCard
                connectionCard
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

    private var appUpdatesCard: some View {
        let palette = GeminiPalette(scheme: colorScheme)
        let upd = store.updateStatus
        let signing = upd?.signing
        let hasBinaryRelease = upd?.canHotUpdateBinary == true
        let semverComparison: Int? = {
            guard let current = upd?.currentVersion, let latest = upd?.latestVersion, !latest.isEmpty else { return nil }
            return UpdateService.compareSemver(latest, current)
        }()
        let hasUpdate = upd?.updateAvailable == true || (semverComparison.map { $0 > 0 } ?? false)
        let isExactSameRelease = !hasUpdate && (semverComparison == 0)
        let isNewerThanPublishedRelease = !hasUpdate && (semverComparison.map { $0 < 0 } ?? false)

        return SectionCard(
            title: lang.text(zh: "软件更新与热更新通道", en: "Software Updates & Hot-Update Channel"),
            subtitle: hasBinaryRelease
                ? lang.text(
                    zh: "从 GitHub Releases 下载已签名的预编译版本（经 SHA-256 校验）并秒级热替换应用，无需 Xcode 编译。",
                    en: "Downloads signed prebuilt releases from GitHub Releases (SHA-256 verified) and swaps the app in seconds — no Xcode build required."
                )
                : lang.text(
                    zh: "优先检查 GitHub Releases，若尚无预编译版本则自动回退到源码重建。",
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
                            Label(lang.text(zh: "检查更新", en: "Check"), systemImage: "arrow.triangle.2.circlepath")
                        }
                    }
                    .buttonStyle(.geminiTonal)
                    .disabled(store.isCheckingUpdates || store.isUpdatingApp)

                    if hasUpdate {
                        Button {
                            Task {
                                let shouldTerminate = await store.installUpdateAndRelaunch(preferReleaseBinary: true)
                                if shouldTerminate {
                                    NSApp.terminate(nil)
                                }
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
                                if shouldTerminate {
                                    NSApp.terminate(nil)
                                }
                            }
                        } label: {
                            if store.isUpdatingApp {
                                ProgressView().controlSize(.small)
                            } else {
                                Label(
                                    lang.text(zh: "重新安装", en: "Reinstall"),
                                    systemImage: "arrow.clockwise"
                                )
                            }
                        }
                        .buttonStyle(.geminiTonal)
                        .disabled(store.isUpdatingApp)
                    } else if isNewerThanPublishedRelease {
                        StatusBadge(
                            text: lang.text(zh: "已是最新", en: "Up to Date"),
                            tone: .positive
                        )
                    } else if !hasBinaryRelease {
                        Button {
                            Task {
                                let shouldTerminate = await store.installUpdateAndRelaunch(preferReleaseBinary: true)
                                if shouldTerminate {
                                    NSApp.terminate(nil)
                                }
                            }
                        } label: {
                            if store.isUpdatingApp {
                                ProgressView().controlSize(.small)
                            } else {
                                Label(
                                    lang.text(zh: "从源码重建", en: "Rebuild from Source"),
                                    systemImage: "arrow.down.circle"
                                )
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
                        : lang.text(zh: "当前版本 \(upd?.currentVersion ?? "0.2.0")", en: "Version \(upd?.currentVersion ?? "0.2.0")")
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
                            zh: "证书：\(trustedAuthority)。后续热更新将自动使用该身份重签，macOS 会永久保留辅助功能与完全磁盘访问权限。",
                            en: "Certificate: \(trustedAuthority). Hot updates automatically re-sign with this identity so macOS preserves Accessibility & Full Disk Access permissions."
                        )
                        : lang.text(
                            zh: "在 gemini-web-app 中运行一次 ./scripts/setup_local_signing_cert.sh，此后每次热更新都会自动复用该证书，不再反复弹窗授权。",
                            en: "Run ./scripts/setup_local_signing_cert.sh once in gemini-web-app. Every future hot update will auto-detect that certificate so macOS never re-prompts for permissions."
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
                                    if shouldTerminate {
                                        NSApp.terminate(nil)
                                    }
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

    private var cookieAuthCard: some View {
        let perms = store.permissions
        return SectionCard(
            title: lang.text(zh: "浏览器会话与 Cookie", en: "Browser Session & Cookies"),
            subtitle: lang.text(
                zh: "支持交互式刷新与无头 --once 触发，无需额外辅助应用。",
                en: "Supports interactive refresh and headless --once triggers without a separate helper app."
            ),
            trailing: {
                Button {
                    Task { await store.refreshCookiesNow() }
                } label: {
                    if store.isRefreshingCookies {
                        ProgressView().controlSize(.small)
                    } else {
                        Label(lang.text(zh: "刷新 Cookie", en: "Refresh Cookies"), systemImage: "key.radiowaves.forward")
                    }
                }
                .buttonStyle(.geminiTonal)
                .disabled(store.isRefreshingCookies)
            }
        ) {
            let palette = GeminiPalette(scheme: colorScheme)
            VStack(alignment: .leading, spacing: 0) {
                flatStatusRow(
                    title: lang.text(zh: "已验证 Cookie 缓存", en: "Verified Cookie Cache"),
                    detail: perms?.cookieCacheModifiedAt.map {
                        lang.text(
                            zh: "更新于 \(Formatters.relativeTime($0, lang: lang))",
                            en: "Updated \(Formatters.relativeTime($0, lang: lang))"
                        )
                    } ?? lang.text(zh: "尚未发现缓存的浏览器会话。", en: "No cached browser session found yet."),
                    tone: (perms?.cookieCacheFresh ?? false) ? .positive : .warning,
                    palette: palette
                )
                Divider().overlay(palette.dividerSubtle)
                flatStatusRow(
                    title: lang.text(zh: "Chrome 配置文件访问", en: "Chrome Profile Access"),
                    detail: (perms?.chromeCookiesReadable ?? false)
                        ? lang.text(
                            zh: "可通过钥匙串安全存储读取 Chrome Default/Cookies。",
                            en: "Chrome Default/Cookies is readable via Keychain Safe Storage."
                        )
                        : lang.text(
                            zh: "受 macOS 隐私保护限制，批准完全磁盘访问权限后即可无感读取。",
                            en: "Chrome cookies are protected by macOS privacy controls until you approve Full Disk Access."
                        ),
                    tone: (perms?.chromeCookiesReadable ?? false) ? .positive : .neutral,
                    palette: palette
                )
                if let receipt = perms?.lastCookieRefresh {
                    let modeVal = receipt.mode ?? "once"
                    let verifiedVal = (receipt.verified ?? false)
                        ? lang.text(zh: "是", en: "true")
                        : lang.text(zh: "否", en: "false")
                    Divider().overlay(palette.dividerSubtle)
                    flatStatusRow(
                        title: lang.text(zh: "最近一次刷新回执", en: "Last Refresh Receipt"),
                        detail: lang.text(
                            zh: "\(receipt.checkedAt ?? "未知") · 模式 \(modeVal) · 已校验 \(verifiedVal)",
                            en: "\(receipt.checkedAt ?? "unknown") · mode=\(modeVal) · verified=\(verifiedVal)"
                        ) + (receipt.error.map { " · \($0)" } ?? ""),
                        tone: receipt.ok ? .positive : .warning,
                        palette: palette
                    )
                }
                HStack(spacing: 10) {
                    if perms?.chromeCookiesReadable != true {
                        Button {
                            PermissionGuideWindowController.shared.present(kind: .fullDiskAccess, store: store)
                        } label: {
                            Label(lang.text(zh: "批准完全磁盘访问", en: "Grant Full Disk Access"), systemImage: "hand.draw")
                        }
                        .buttonStyle(.geminiPrimaryCompact)
                    }
                    Button(lang.text(zh: "打开隐私与安全性设置", en: "Open Privacy & Security Settings")) {
                        store.openFullDiskAccessSettings()
                    }
                    .buttonStyle(.geminiGhost)
                }
                .padding(.top, 10)
            }
        }
    }

    private var macOSPermissionsOverviewCard: some View {
        let palette = GeminiPalette(scheme: colorScheme)
        let perms = store.permissions
        let signingOK = store.updateStatus?.signing.isStableSigned == true
        let axOK = perms?.accessibilityTrusted ?? store.isPermissionGranted(.accessibility)
        let fdaOK = perms?.chromeCookiesReadable ?? store.isPermissionGranted(.fullDiskAccess)
        let usingStudioHost = store.isApproverUsingStudioHost
        let trustedAuthority = store.updateStatus?.signing.authority ?? lang.text(zh: "受信任证书", en: "Trusted")

        return SectionCard(
            title: lang.text(zh: "macOS 权限与原生托管模式", en: "macOS Permissions & Native Mode"),
            subtitle: lang.text(
                zh: "点击按钮将打开系统设置并在底部停靠拖拽条，直接向上拖入列表即可完成授权。",
                en: "Clicking opens System Settings with a docked bottom drag bar — just drag straight up into the list."
            ),
            trailing: {
                HStack(spacing: 8) {
                    if axOK && !usingStudioHost {
                        Button {
                            Task { await store.migrateApproverToStudioHost() }
                        } label: {
                            Label(lang.text(zh: "切换为原生托管", en: "Switch to Native Host"), systemImage: "arrow.triangle.2.circlepath")
                        }
                        .buttonStyle(.geminiTonalCompact)
                    }
                    if !axOK {
                        Button {
                            PermissionGuideWindowController.shared.present(kind: .accessibility, store: store)
                        } label: {
                            Label(lang.text(zh: "批准辅助功能", en: "Grant Accessibility"), systemImage: "hand.draw")
                        }
                        .buttonStyle(.geminiPrimaryCompact)
                    }
                    if !fdaOK {
                        Button {
                            PermissionGuideWindowController.shared.present(kind: .fullDiskAccess, store: store)
                        } label: {
                            Label(lang.text(zh: "批准完全磁盘访问", en: "Grant Full Disk Access"), systemImage: "hand.draw")
                        }
                        .buttonStyle(.geminiPrimaryCompact)
                    }
                    if axOK && fdaOK {
                        StatusBadge(text: lang.text(zh: "权限已就绪", en: "All Granted"), tone: .positive)
                    }
                }
            }
        ) {
            VStack(alignment: .leading, spacing: 0) {
                flatStatusRow(
                    title: lang.text(zh: "1. 持久化代码签名", en: "1. Persistent Signing"),
                    detail: signingOK
                        ? lang.text(
                            zh: "已启用（\(trustedAuthority)）— 热更新后自动保留权限。",
                            en: "Active (\(trustedAuthority)) — preserved across hot updates."
                        )
                        : lang.text(
                            zh: "当前为临时签名 — 重新构建后权限可能重置，建议配置持久化证书。",
                            en: "Ad-hoc signed — permissions may reset on rebuild unless signed with a persistent certificate."
                        ),
                    tone: signingOK ? .positive : .neutral,
                    palette: palette
                )
                Divider().overlay(palette.dividerSubtle)
                flatStatusRow(
                    title: lang.text(zh: "2. 辅助功能", en: "2. Accessibility"),
                    detail: axOK
                        ? lang.text(
                            zh: "已为 \(perms?.appBundlePath ?? "Gemini Web Studio.app") 批准。",
                            en: "Granted for \(perms?.appBundlePath ?? "Gemini Web Studio.app")."
                        )
                        : lang.text(
                            zh: "尚未批准 — 点击「批准辅助功能」弹出底部拖拽条，直接向上拖入列表即可。",
                            en: "Not granted yet — click Grant Accessibility to open the docked drag bar and drag straight up."
                        ),
                    tone: axOK ? .positive : .warning,
                    palette: palette
                )
                Divider().overlay(palette.dividerSubtle)
                flatStatusRow(
                    title: lang.text(zh: "3. 完全磁盘访问", en: "3. Full Disk Access"),
                    detail: fdaOK
                        ? lang.text(
                            zh: "已批准 — 后台无感 Chrome Cookie 刷新已畅通。",
                            en: "Granted — background Chrome cookie & privacy reads are unblocked."
                        )
                        : lang.text(
                            zh: "尚未批准 — 点击「批准完全磁盘访问」弹出底部拖拽条，启用无感 Cookie 刷新。",
                            en: "Not granted yet — click Grant Full Disk Access to open the docked drag bar for seamless cookie refresh."
                        ),
                    tone: fdaOK ? .positive : .neutral,
                    palette: palette
                )
                Divider().overlay(palette.dividerSubtle)
                flatStatusRow(
                    title: lang.text(zh: "4. 自动批准托管模式", en: "4. Approver Host Mode"),
                    detail: usingStudioHost
                        ? lang.text(
                            zh: "Studio 原生托管（--run-approver）— 直接继承本应用辅助功能权限，无需 cua-driver。",
                            en: "Native Studio Host (--run-approver) — inherits Studio TCC Accessibility, no cua-driver required."
                        )
                        : lang.text(
                            zh: "外部 CLI / cua-driver 回退模式 — 批准辅助功能后即可切换为原生托管。",
                            en: "External CLI / cua-driver fallback — switch to Native Studio Host after granting Accessibility."
                        ),
                    tone: usingStudioHost ? .positive : .neutral,
                    palette: palette
                )
                Divider().overlay(palette.dividerSubtle)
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
                                store.setLaunchAtLogin(newValue, isChinese: lang.isChinese)
                            }
                        )
                    )
                    .toggleStyle(.switch)
                    .labelsHidden()
                }
                .padding(.vertical, 10)
            }
        }
    }

    private var accessibilityCard: some View {
        let perms = store.permissions
        let isTrusted = perms?.accessibilityTrusted ?? store.isPermissionGranted(.accessibility)
        let isStableSigned = store.updateStatus?.signing.isStableSigned == true
        return SectionCard(
            title: lang.text(zh: "macOS 辅助功能", en: "macOS Accessibility"),
            subtitle: lang.text(
                zh: "用于扫描 Gemini.app 确认弹窗。点击「批准辅助功能」会打开系统设置并在底部停靠拖拽条，向上拖入即可。",
                en: "Used for Gemini.app confirmation scanning. Click Grant Accessibility to open System Settings with a docked bottom drag bar — just drag straight up."
            ),
            trailing: {
                HStack(spacing: 8) {
                    if !isTrusted {
                        Button {
                            PermissionGuideWindowController.shared.present(kind: .accessibility, store: store)
                        } label: {
                            Label(lang.text(zh: "批准辅助功能", en: "Grant Accessibility"), systemImage: "hand.draw")
                        }
                        .buttonStyle(.geminiPrimary)
                    } else {
                        Button(lang.text(zh: "打开辅助功能设置", en: "Open Accessibility")) {
                            store.openAccessibilitySettings()
                        }
                        .buttonStyle(.geminiTonal)
                    }
                }
            }
        ) {
            let palette = GeminiPalette(scheme: colorScheme)
            VStack(alignment: .leading, spacing: 0) {
                flatStatusRow(
                    title: lang.text(zh: "Studio 应用辅助功能", en: "Studio App Accessibility"),
                    detail: isTrusted
                        ? lang.text(
                            zh: "已为 \(perms?.appBundlePath ?? "Gemini Web Studio.app") 批准。",
                            en: "Granted for \(perms?.appBundlePath ?? "Gemini Web Studio.app")."
                        )
                        : (isStableSigned
                            ? lang.text(
                                zh: "此应用包尚未获批。点击「批准辅助功能」后将 Gemini Web Studio.app 向上拖入列表即可。",
                                en: "Not granted yet for this app bundle. Click Grant Accessibility and drag Gemini Web Studio.app straight up into the list."
                            )
                            : lang.text(
                                zh: "此应用包尚未获批。建议先运行一次 setup_local_signing_cert.sh，确保更新后权限持久保留。",
                                en: "Not granted yet for this app bundle. Sign once with setup_local_signing_cert.sh so grants persist across updates."
                            )),
                    tone: isTrusted ? .positive : .neutral,
                    palette: palette
                )
                Divider().overlay(palette.dividerSubtle)
                flatStatusRow(
                    title: lang.text(zh: "Gemini.app 进程状态", en: "Gemini.app Process"),
                    detail: (perms?.geminiAppRunning ?? false)
                        ? lang.text(zh: "com.google.GeminiMacOS 正在此 Mac 上运行。", en: "com.google.GeminiMacOS is active on this Mac.")
                        : lang.text(zh: "使用原生 Mac 确认扫描时请启动 Gemini.app。", en: "Launch Gemini.app when using native Mac confirmation scanning."),
                    tone: (perms?.geminiAppRunning ?? false) ? .positive : .neutral,
                    palette: palette
                )
            }
        }
    }

    private var connectionCard: some View {
        let palette = GeminiPalette(scheme: colorScheme)
        return SectionCard(
            title: lang.text(zh: "控制平面连接", en: "Control Plane Connection"),
            subtitle: lang.text(
                zh: "连接到本地网关或远程反向代理实例。",
                en: "Point Studio at the local gateway or a remote reverse-proxied instance."
            )
        ) {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 14) {
                    Text(lang.text(zh: "网关地址", en: "Gateway URL"))
                        .font(.system(size: 13.5, weight: .medium))
                        .foregroundStyle(palette.textSecondary)
                        .frame(width: 104, alignment: .leading)
                    TextField("http://127.0.0.1:18090", text: $draftBaseURL)
                        .textFieldStyle(.plain)
                        .font(.system(size: 13.5, design: .monospaced))
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .background(palette.surfaceElevated, in: Capsule())
                        .overlay(Capsule().strokeBorder(palette.glassStroke, lineWidth: 0.6))
                }
                HStack(spacing: 14) {
                    Text(lang.text(zh: "API 密钥", en: "API Key"))
                        .font(.system(size: 13.5, weight: .medium))
                        .foregroundStyle(palette.textSecondary)
                        .frame(width: 104, alignment: .leading)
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
                    .padding(.vertical, 10)
                    .background(palette.surfaceElevated, in: Capsule())
                    .overlay(Capsule().strokeBorder(palette.glassStroke, lineWidth: 0.6))
                }
                HStack {
                    Spacer()
                    Button(lang.text(zh: "保存并重连", en: "Save & Reconnect")) {
                        store.gatewayBaseURL = draftBaseURL.trimmingCharacters(in: .whitespacesAndNewlines)
                        store.apiKey = draftAPIKey.trimmingCharacters(in: .whitespacesAndNewlines)
                        Task { await store.refreshAll() }
                    }
                    .buttonStyle(.geminiPrimary)
                }
            }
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
        try? proc.run()
    }
}
