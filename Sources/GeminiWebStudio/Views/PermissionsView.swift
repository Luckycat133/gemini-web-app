import GeminiWebCoreKit
import SwiftUI

struct PermissionsView: View {
    @Bindable var store: AppStore
    @State private var draftBaseURL: String = ""
    @State private var draftAPIKey: String = ""

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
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
