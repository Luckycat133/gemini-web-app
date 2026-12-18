import AppKit
import GeminiWebCoreKit
import SwiftUI

struct PermissionsView: View {
    @Bindable var store: AppStore
    @State private var draftBaseURL: String = ""
    @State private var draftAPIKey: String = ""
    @State private var copiedSigningCmd: Bool = false
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                GeminiPageHeader(
                    title: "Updates & Permissions",
                    subtitle: "One-click GitHub Release hot updates, persistent local signing, and macOS session auth."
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
        }
    }

    private var appUpdatesCard: some View {
        let palette = GeminiPalette(scheme: colorScheme)
        let upd = store.updateStatus
        let signing = upd?.signing
        let hasBinaryRelease = upd?.canHotUpdateBinary == true
        let hasUpdate = upd?.updateAvailable == true

        return SectionCard(
            title: "Software Updates & Hot-Update Channel",
            subtitle: hasBinaryRelease
                ? "Downloads signed prebuilt releases from GitHub Releases (SHA-256 verified) and swaps the app in seconds — no Xcode build required."
                : "Checks GitHub Releases first and falls back to source rebuilds when no release binary is published yet.",
            trailing: {
                HStack(spacing: 8) {
                    Button {
                        Task { await store.checkForUpdates(silent: false) }
                    } label: {
                        if store.isCheckingUpdates {
                            ProgressView().controlSize(.small)
                        } else {
                            Label("Check", systemImage: "arrow.triangle.2.circlepath")
                        }
                    }
                    .buttonStyle(.geminiTonal)
                    .disabled(store.isCheckingUpdates || store.isUpdatingApp)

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
                                hasUpdate
                                    ? (hasBinaryRelease ? "Hot Update \(upd?.latestTag ?? "")" : "Update & Relaunch")
                                    : (hasBinaryRelease ? "Reinstall \(upd?.latestTag ?? "Release")" : "Rebuild from Source"),
                                systemImage: "arrow.down.circle"
                            )
                        }
                    }
                    .buttonStyle(.geminiPrimary)
                    .disabled(store.isUpdatingApp)
                }
            }
        ) {
            VStack(alignment: .leading, spacing: 10) {
                GeminiStatusRow(
                    title: hasUpdate
                        ? (hasBinaryRelease
                            ? "New Release \(upd?.latestTag ?? "") Available"
                            : "Update Available (\(upd?.commitsBehind ?? 0) new commits)")
                        : "Version \(upd?.currentVersion ?? "0.2.0")" + (upd?.currentCommit.map { " (\($0))" } ?? ""),
                    detail: {
                        if let err = upd?.errorMessage { return err }
                        if let u = upd, u.updateAvailable {
                            var parts: [String] = []
                            if let summary = u.latestSummary, !summary.isEmpty { parts.append(summary) }
                            if let sz = u.releaseAssetSize { parts.append(Formatters.bytes(sz)) }
                            if u.releaseChecksumURL != nil { parts.append("SHA-256 verified") }
                            return parts.isEmpty ? "Ready to download and relaunch." : parts.joined(separator: " · ")
                        }
                        if let tag = upd?.latestTag, hasBinaryRelease {
                            return "Up to date with GitHub Release \(tag)"
                        }
                        return "Up to date · Checked against GitHub Releases & origin/main"
                    }(),
                    tone: upd?.errorMessage != nil ? .warning : (hasUpdate ? .accent : .positive)
                )

                if let notes = upd?.releaseNotes, !notes.isEmpty, hasUpdate {
                    Text(notes)
                        .font(.system(size: 12.5))
                        .foregroundStyle(palette.textSecondary)
                        .lineLimit(5)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(palette.surfaceElevated, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                }

                if store.isUpdatingApp, let stage = store.updateStageText {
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
                    .padding(.horizontal, 14)
                    .padding(.vertical, 12)
                    .background(palette.surfaceElevated, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                }

                GeminiStatusRow(
                    title: (signing?.isStableSigned == true)
                        ? "Persistent Code Signing Active"
                        : "Ad-hoc Signed (Permissions Reset on Update)",
                    detail: (signing?.isStableSigned == true)
                        ? "Certificate: \(signing?.authority ?? "Trusted"). Hot updates automatically re-sign with this identity so macOS preserves Accessibility & Automation permissions."
                        : "Run ./scripts/setup_local_signing_cert.sh once in gemini-web-app. Every future hot update will auto-detect that certificate so macOS never re-prompts for permissions.",
                    tone: (signing?.isStableSigned == true) ? .positive : .neutral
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
                            Label(copiedSigningCmd ? "Copied Command" : "Copy Signing Setup Command", systemImage: copiedSigningCmd ? "checkmark" : "doc.on.doc")
                        }
                        .buttonStyle(.geminiTonalCompact)

                        Button {
                            openTerminalWithCommand(setupCmd)
                        } label: {
                            Label("Run Setup in Terminal", systemImage: "terminal")
                        }
                        .buttonStyle(.geminiGhost)
                    }
                }

                if let pageStr = upd?.releasePageURL, let pageURL = URL(string: pageStr) {
                    HStack(spacing: 10) {
                        Button("View Release on GitHub") {
                            NSWorkspace.shared.open(pageURL)
                        }
                        .buttonStyle(.geminiGhost)

                        if hasBinaryRelease {
                            Button("Rebuild from Source") {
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
                    .padding(.top, 2)
                }
            }
        }
    }

    private var cookieAuthCard: some View {
        let perms = store.permissions
        return SectionCard(
            title: "Browser Session & Cookies",
            subtitle: "Supports interactive refresh and headless --once triggers without a separate helper app.",
            trailing: {
                Button {
                    Task { await store.refreshCookiesNow() }
                } label: {
                    if store.isRefreshingCookies {
                        ProgressView().controlSize(.small)
                    } else {
                        Label("Refresh Cookies", systemImage: "key.radiowaves.forward")
                    }
                }
                .buttonStyle(.geminiTonal)
                .disabled(store.isRefreshingCookies)
            }
        ) {
            VStack(alignment: .leading, spacing: 10) {
                GeminiStatusRow(
                    title: "Verified Cookie Cache",
                    detail: perms?.cookieCacheModifiedAt.map { "Updated \(Formatters.relativeTime($0))" } ?? "No cached browser session found yet.",
                    tone: (perms?.cookieCacheFresh ?? false) ? .positive : .warning
                )
                GeminiStatusRow(
                    title: "Chrome Profile Access",
                    detail: (perms?.chromeCookiesReadable ?? false)
                        ? "Chrome Default/Cookies is readable via Keychain Safe Storage."
                        : "Chrome cookies are protected by macOS privacy controls until you approve Keychain/Files access.",
                    tone: (perms?.chromeCookiesReadable ?? false) ? .positive : .neutral
                )
                if let receipt = perms?.lastCookieRefresh {
                    GeminiStatusRow(
                        title: "Last Refresh Receipt",
                        detail: "\(receipt.checkedAt ?? "unknown") · mode=\(receipt.mode ?? "once") · verified=\(receipt.verified ?? false)"
                            + (receipt.error.map { " · \($0)" } ?? ""),
                        tone: receipt.ok ? .positive : .warning
                    )
                }
                HStack(spacing: 10) {
                    if perms?.chromeCookiesReadable != true {
                        Button {
                            PermissionGuideWindowController.shared.present(kind: .fullDiskAccess, store: store)
                        } label: {
                            Label("Grant Full Disk Access (Drag & Approve)", systemImage: "hand.draw")
                        }
                        .buttonStyle(.geminiPrimaryCompact)
                    }
                    Button("Open Privacy & Security Settings") {
                        store.openFullDiskAccessSettings()
                    }
                    .buttonStyle(.geminiGhost)
                }
            }
        }
    }

    private var macOSPermissionsOverviewCard: some View {
        let perms = store.permissions
        let signingOK = store.updateStatus?.signing.isStableSigned == true
        let axOK = perms?.accessibilityTrusted ?? false
        let fdaOK = perms?.chromeCookiesReadable ?? false
        let usingStudioHost = store.isApproverUsingStudioHost

        return SectionCard(
            title: "macOS Permissions & Native Mode",
            subtitle: "Unified status for persistent signing, TCC grants, and native Studio-hosted auto-approval.",
            trailing: {
                HStack(spacing: 8) {
                    if axOK && !usingStudioHost {
                        Button {
                            Task { await store.migrateApproverToStudioHost() }
                        } label: {
                            Label("切换为原生托管", systemImage: "arrow.triangle.2.circlepath")
                        }
                        .buttonStyle(.geminiTonal)
                    }
                    Button {
                        let initialKind: PermissionGuideKind = axOK ? .fullDiskAccess : .accessibility
                        PermissionGuideWindowController.shared.present(kind: initialKind, store: store)
                    } label: {
                        Label("打开权限向导", systemImage: "hand.draw")
                    }
                    .buttonStyle(.geminiPrimary)
                }
            }
        ) {
            VStack(alignment: .leading, spacing: 10) {
                GeminiStatusRow(
                    title: "1. Persistent Signing",
                    detail: signingOK
                        ? "Active (\(store.updateStatus?.signing.authority ?? "Trusted")) — preserved across hot updates."
                        : "Ad-hoc signed — permissions may reset on rebuild unless signed with a persistent certificate.",
                    tone: signingOK ? .positive : .neutral
                )
                GeminiStatusRow(
                    title: "2. Accessibility",
                    detail: axOK
                        ? "Granted for \(perms?.appBundlePath ?? "Gemini Web Studio.app")."
                        : "Not granted yet — drag Gemini Web Studio into Accessibility via the wizard.",
                    tone: axOK ? .positive : .warning
                )
                GeminiStatusRow(
                    title: "3. Full Disk Access",
                    detail: fdaOK
                        ? "Granted — background Chrome cookie & privacy reads are unblocked."
                        : "Not granted yet — optional for seamless Chrome cookie refresh.",
                    tone: fdaOK ? .positive : .neutral
                )
                GeminiStatusRow(
                    title: "4. Approver Host Mode",
                    detail: usingStudioHost
                        ? "Native Studio Host (--run-approver) — inherits Studio TCC Accessibility, no cua-driver required."
                        : "External CLI / cua-driver fallback — switch to Native Studio Host after granting Accessibility.",
                    tone: usingStudioHost ? .positive : .neutral
                )
            }
        }
    }

    private var accessibilityCard: some View {
        let perms = store.permissions
        let isTrusted = perms?.accessibilityTrusted ?? false
        let isStableSigned = store.updateStatus?.signing.isStableSigned == true
        return SectionCard(
            title: "macOS Accessibility",
            subtitle: "Used for Gemini.app confirmation scanning. Click Grant Accessibility to open System Settings alongside a draggable approval helper.",
            trailing: {
                HStack(spacing: 8) {
                    if !isTrusted {
                        Button {
                            PermissionGuideWindowController.shared.present(kind: .accessibility, store: store)
                        } label: {
                            Label("Grant Accessibility", systemImage: "hand.draw")
                        }
                        .buttonStyle(.geminiPrimary)
                    } else {
                        Button("Open Accessibility") {
                            store.openAccessibilitySettings()
                        }
                        .buttonStyle(.geminiTonal)
                    }
                }
            }
        ) {
            VStack(alignment: .leading, spacing: 10) {
                GeminiStatusRow(
                    title: "Studio App Accessibility",
                    detail: isTrusted
                        ? "Granted for \(perms?.appBundlePath ?? "Gemini Web Studio.app")."
                        : (isStableSigned
                            ? "Not granted yet for this app bundle. Open the Permission Wizard to drag Gemini Web Studio into Accessibility."
                            : "Not granted yet for this app bundle. Sign once with setup_local_signing_cert.sh so grants persist across updates."),
                    tone: isTrusted ? .positive : .neutral
                )
                GeminiStatusRow(
                    title: "Gemini.app Process",
                    detail: (perms?.geminiAppRunning ?? false)
                        ? "com.google.GeminiMacOS is active on this Mac."
                        : "Launch Gemini.app when using native Mac confirmation scanning.",
                    tone: (perms?.geminiAppRunning ?? false) ? .positive : .neutral
                )
            }
        }
    }

    private var connectionCard: some View {
        let palette = GeminiPalette(scheme: colorScheme)
        return SectionCard(
            title: "Control Plane Connection",
            subtitle: "Point Studio at the local gateway or a remote reverse-proxied instance."
        ) {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 14) {
                    Text("Gateway URL")
                        .font(.system(size: 13.5, weight: .medium))
                        .foregroundStyle(palette.textSecondary)
                        .frame(width: 104, alignment: .leading)
                    TextField("http://127.0.0.1:18090", text: $draftBaseURL)
                        .textFieldStyle(.plain)
                        .font(.system(size: 13.5, design: .monospaced))
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .background(palette.surfaceElevated, in: Capsule())
                }
                HStack(spacing: 14) {
                    Text("API Key")
                        .font(.system(size: 13.5, weight: .medium))
                        .foregroundStyle(palette.textSecondary)
                        .frame(width: 104, alignment: .leading)
                    SecureField("Optional (when GEMINI_GATEWAY_API_KEY is set)", text: $draftAPIKey)
                        .textFieldStyle(.plain)
                        .font(.system(size: 13.5))
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .background(palette.surfaceElevated, in: Capsule())
                }
                HStack {
                    Spacer()
                    Button("Save & Reconnect") {
                        store.gatewayBaseURL = draftBaseURL.trimmingCharacters(in: .whitespacesAndNewlines)
                        store.apiKey = draftAPIKey.trimmingCharacters(in: .whitespacesAndNewlines)
                        Task { await store.refreshAll() }
                    }
                    .buttonStyle(.geminiPrimary)
                }
            }
        }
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
