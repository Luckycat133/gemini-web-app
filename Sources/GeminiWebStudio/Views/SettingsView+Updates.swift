import AppKit
import GeminiWebCoreKit
import SwiftUI

extension SettingsView {
    var appUpdatesCard: some View {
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
                                    .animation(StudioMotion.spring(reduceMotion: reduceMotion, response: 0.3, dampingFraction: 0.85), value: fraction)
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

    var diagnosticsCard: some View {
        SectionCard(
            title: lang.text(zh: "诊断支持", en: "Diagnostics & Support"),
            subtitle: lang.text(
                zh: "复制已脱敏的运行时诊断报告，不含 Cookie、提示词或 API 密钥。",
                en: "Copy a sanitized diagnostics report with zero cookies, prompts, or API keys."
            ),
            trailing: {
                Button {
                    let report = store.sanitizedDiagnosticsReport()
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(report, forType: .string)
                    store.showBanner(lang.text(zh: "已复制脱敏诊断报告", en: "Copied sanitized diagnostics report"))
                } label: {
                    Label(lang.text(zh: "复制脱敏诊断报告", en: "Copy Sanitized Diagnostics"), systemImage: "doc.on.doc")
                }
                .buttonStyle(.geminiTonalCompact)
            }
        ) {
            EmptyView()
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
