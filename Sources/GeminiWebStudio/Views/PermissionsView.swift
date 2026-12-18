import AppKit
import GeminiWebCoreKit
import SwiftUI

struct PermissionsView: View {
    @Bindable var store: AppStore
    @State private var draftBaseURL: String = ""
    @State private var draftAPIKey: String = ""

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                appUpdatesCard
                cookieAuthCard
                accessibilityCard
                connectionCard
            }
            .padding(.horizontal, 24)
            .padding(.top, 6)
            .padding(.bottom, 28)
        }
        .onAppear {
            draftBaseURL = store.gatewayBaseURL
            draftAPIKey = store.apiKey
        }
    }

    private var appUpdatesCard: some View {
        let upd = store.updateStatus
        let signing = upd?.signing
        return SectionCard(
            title: "App Updates & Code Signing",
            subtitle: "One-click update from origin/main. Sign with a stable certificate so macOS preserves Accessibility & Automation permissions across updates (just like Codex).",
            trailing: {
                HStack(spacing: 8) {
                    Button {
                        Task { await store.checkForUpdates(silent: false) }
                    } label: {
                        if store.isCheckingUpdates {
                            ProgressView().controlSize(.small)
                        } else {
                            Label("Check for Updates", systemImage: "arrow.triangle.2.circlepath")
                        }
                    }
                    .buttonStyle(.geminiTonal)
                    .disabled(store.isCheckingUpdates || store.isUpdatingApp)

                    Button {
                        Task {
                            let shouldTerminate = await store.installUpdateAndRelaunch()
                            if shouldTerminate {
                                NSApp.terminate(nil)
                            }
                        }
                    } label: {
                        if store.isUpdatingApp {
                            ProgressView().controlSize(.small)
                        } else {
                            Label(
                                (upd?.updateAvailable == true) ? "Update & Relaunch" : "Rebuild & Reinstall",
                                systemImage: "arrow.down.circle"
                            )
                        }
                    }
                    .buttonStyle(.geminiPrimary)
                    .disabled(store.isUpdatingApp || (upd?.repoPath == nil))
                }
            }
        ) {
            VStack(alignment: .leading, spacing: 10) {
                statusRow(
                    title: (upd?.updateAvailable == true)
                        ? "Update Available (\(upd?.commitsBehind ?? 0) new commit(s))"
                        : "Version \(upd?.currentVersion ?? "0.1.0") (\(upd?.currentCommit ?? "local"))",
                    ok: !(upd?.updateAvailable ?? false) && upd?.errorMessage == nil,
                    detail: {
                        if let err = upd?.errorMessage { return err }
                        if let u = upd, u.updateAvailable {
                            return "Latest origin/main: \(u.latestCommit ?? "") \(u.latestSummary ?? "")"
                        }
                        if let repo = upd?.repoPath {
                            return "Up to date · Source repo: \(repo)"
                        }
                        return "Click Check for Updates to inspect origin/main."
                    }()
                )
                statusRow(
                    title: (signing?.isStableSigned == true)
                        ? "Stable Code Signing Active (Permissions Persist Across Updates)"
                        : "Ad-hoc Signed (macOS Resets Permissions on Rebuild)",
                    ok: signing?.isStableSigned ?? false,
                    detail: (signing?.isStableSigned == true)
                        ? "Authority: \(signing?.authority ?? "Certificate"). Updating will keep your macOS TCC permissions intact."
                        : "Run ./scripts/setup_local_signing_cert.sh once in gemini-web-app to create a trusted local certificate; bundle_app.sh auto-detects it on every future click-to-update."
                )
            }
        }
    }

    private var cookieAuthCard: some View {
        let perms = store.permissions
        return SectionCard(
            title: "Browser Cookies & Session Auth",
            subtitle: "Absorbs Gemini Cookie Refresh.app — supports both interactive refresh and headless --once triggers.",
            trailing: {
                Button {
                    Task { await store.refreshCookiesNow() }
                } label: {
                    if store.isRefreshingCookies {
                        ProgressView().controlSize(.small)
                    } else {
                        Label("Refresh Cookies Now", systemImage: "key.radiowaves.forward")
                    }
                }
                .buttonStyle(.geminiPrimary)
                .disabled(store.isRefreshingCookies)
            }
        ) {
            VStack(alignment: .leading, spacing: 10) {
                statusRow(
                    title: "Chrome Default Profile Cookies Present",
                    ok: perms?.chromeCookiesReadable ?? false,
                    detail: (perms?.chromeCookiesReadable ?? false)
                        ? "Chrome Default/Cookies is readable. Refreshing uses macOS Chrome Safe Storage Keychain."
                        : "Chrome Default/Cookies not found or blocked. Ensure Chrome is signed in and approve the Keychain prompt on refresh."
                )
                statusRow(
                    title: "Verified Cookie Cache Fresh",
                    ok: perms?.cookieCacheFresh ?? false,
                    detail: perms?.cookieCacheModifiedAt.map { "Last updated \(Formatters.relativeTime($0))" } ?? "No cached browser session found yet."
                )
                if let receipt = perms?.lastCookieRefresh {
                    statusRow(
                        title: "Last Refresh Receipt",
                        ok: receipt.ok,
                        detail: "\(receipt.checkedAt ?? "unknown") · mode=\(receipt.mode ?? "once") · verified=\(receipt.verified ?? false)"
                            + (receipt.error.map { " · \($0)" } ?? "")
                    )
                }
                HStack {
                    Button("Open Privacy & Security Settings") {
                        store.openFullDiskAccessSettings()
                    }
                    .buttonStyle(.geminiTonalCompact)
                }
            }
        }
    }

    private var accessibilityCard: some View {
        let perms = store.permissions
        return SectionCard(
            title: "macOS Accessibility (Gemini.app Auto-Approval)",
            subtitle: "Checks AXIsProcessTrusted() for this App. Note: the background gemini-auto-approve LaunchAgent uses its own TCC grant (or falls back to cua-driver in auto mode).",
            trailing: {
                Button("Open Accessibility Settings") {
                    store.openAccessibilitySettings()
                }
                .buttonStyle(.geminiPrimary)
            }
        ) {
            VStack(alignment: .leading, spacing: 10) {
                statusRow(
                    title: "Studio App Accessibility Trusted (AXIsProcessTrusted)",
                    ok: perms?.accessibilityTrusted ?? false,
                    detail: (perms?.accessibilityTrusted ?? false)
                        ? "Granted for \(perms?.appBundlePath ?? "this app")."
                        : "Not granted for \(perms?.appBundlePath ?? "Gemini Web Studio.app"). Sign with a stable identity (Developer ID / local cert) to avoid TCC resets across rebuilds."
                )
                statusRow(
                    title: "Gemini.app Running",
                    ok: perms?.geminiAppRunning ?? false,
                    detail: (perms?.geminiAppRunning ?? false)
                        ? "Detected com.google.GeminiMacOS active on this Mac."
                        : "Launch Gemini.app to enable Mac confirmation card scanning."
                )
            }
        }
    }

    private var connectionCard: some View {
        SectionCard(
            title: "Control Plane Connection",
            subtitle: "Connect to the local gateway or a remote/tunneled gemini-web-gateway instance."
        ) {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("Gateway URL")
                        .frame(width: 110, alignment: .leading)
                    TextField("http://127.0.0.1:18090", text: $draftBaseURL)
                        .textFieldStyle(.roundedBorder)
                }
                HStack {
                    Text("API Key")
                        .frame(width: 110, alignment: .leading)
                    SecureField("Optional (when GEMINI_GATEWAY_API_KEY is set)", text: $draftAPIKey)
                        .textFieldStyle(.roundedBorder)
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

    private func statusRow(title: String, ok: Bool, detail: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: ok ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                .foregroundStyle(ok ? .green : .orange)
                .padding(.top, 2)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.callout.weight(.medium))
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            }
            Spacer()
        }
    }
}
