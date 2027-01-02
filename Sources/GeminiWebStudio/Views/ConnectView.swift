import AppKit
import GeminiWebCoreKit
import SwiftUI

struct ConnectView: View {
    @Bindable var store: AppStore
    let openModules: () -> Void
    var embeddedInShell: Bool = false

    @State var copiedKey: String?
    @State var copyResetTask: Task<Void, Never>?
    @State var expandedClient: ConnectClientID?

    // LAN sharing draft state (explicit apply)
    @State var draftLANEnabled: Bool = false
    @State var draftRequireAPIKey: Bool = false
    @State var draftLANKey: String = ""
    @State private var didSyncLANDraft: Bool = false
    @State private var lastSyncedLANEnabled: Bool = false
    @State private var lastSyncedLANKey: String = ""

    @Environment(\.colorScheme) var colorScheme
    @Environment(\.studioLang) var lang
    @Environment(\.accessibilityReduceMotion) var reduceMotion

    var body: some View {
        let palette = GeminiPalette(scheme: colorScheme)
        let summary = store.connectEndpointSummary

        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if !embeddedInShell {
                    GeminiPageHeader(
                        title: lang.text(zh: "接入", en: "Connect")
                    )
                }

                endpointsCard(summary: summary, palette: palette)
                clientsCard(palette: palette)
                lanSharingCard(palette: palette)
                genericClientCard(palette: palette)
            }
            .frame(maxWidth: 960, alignment: .leading)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 28)
            .padding(.top, 16)
            .padding(.bottom, 28)
        }
        .task {
            await store.refreshClientConnections()
            syncLANDraftFromStore(force: !didSyncLANDraft)
        }
        .onChange(of: store.selectedConnectModel) { _, _ in
            Task { await store.refreshClientConnections() }
        }
        .onChange(of: store.gatewayBaseURL) { _, _ in
            Task { await store.refreshClientConnections() }
        }
        .onChange(of: store.apiKey) { _, newValue in
            Task { await store.refreshClientConnections() }
            let trimmedNew = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
            if !didSyncLANDraft || draftLANKey == lastSyncedLANKey {
                draftLANKey = trimmedNew
                draftRequireAPIKey = !trimmedNew.isEmpty
                lastSyncedLANKey = trimmedNew
                didSyncLANDraft = true
            }
        }
        .onChange(of: store.lanSharingEnabled) { _, newValue in
            if !didSyncLANDraft || draftLANEnabled == lastSyncedLANEnabled {
                draftLANEnabled = newValue
                lastSyncedLANEnabled = newValue
                didSyncLANDraft = true
            }
        }
    }

    func syncLANDraftFromStore(force: Bool = false) {
        guard force || !didSyncLANDraft else { return }
        let enabled = store.lanSharingEnabled
        let currentKey = store.apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        draftLANEnabled = enabled
        draftLANKey = currentKey
        draftRequireAPIKey = !currentKey.isEmpty
        lastSyncedLANEnabled = enabled
        lastSyncedLANKey = currentKey
        didSyncLANDraft = true
    }

    // MARK: - Card 1: Endpoints & Default Model

    private func endpointsCard(summary: GatewayEndpointSummary, palette: GeminiPalette) -> some View {
        SectionCard(
            title: lang.text(zh: "接口参数与默认模型", en: "Endpoints & Default Model"),
            trailing: {
                StatusBadge(
                    text: store.isGatewayOnline
                        ? lang.text(zh: "网关在线", en: "Online")
                        : lang.text(zh: "网关离线", en: "Gateway Offline"),
                    tone: store.isGatewayOnline ? .positive : .warning
                )
            }
        ) {
            VStack(alignment: .leading, spacing: 10) {
                compactCopyRow(
                    id: "openai-base",
                    label: "OpenAI / Responses",
                    value: summary.openAIBaseURL,
                    palette: palette
                )
                compactCopyRow(
                    id: "anthropic-base",
                    label: "Anthropic",
                    value: summary.anthropicBaseURL,
                    palette: palette
                )
                compactCopyRow(
                    id: "api-key",
                    label: "API Key",
                    value: summary.apiKeyPlaceholder,
                    palette: palette
                )

                Divider().overlay(palette.dividerSubtle).padding(.vertical, 2)

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(summary.models, id: \.self) { model in
                            let selected = store.effectiveConnectModel == model
                            Button {
                                store.selectedConnectModel = model
                            } label: {
                                Text(model)
                                    .font(.system(size: 11.5, weight: selected ? .semibold : .regular, design: .monospaced))
                                    .foregroundStyle(selected ? palette.onPrimary : palette.textPrimary)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 5)
                                    .background(
                                        selected ? palette.primaryFill : palette.surfaceChip,
                                        in: RoundedRectangle(cornerRadius: 7, style: .continuous)
                                    )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                HStack(spacing: 8) {
                    Button {
                        Task { await store.runEndpointPreflight() }
                    } label: {
                        if store.isRunningPreflight {
                            HStack(spacing: 6) {
                                ProgressView().controlSize(.mini)
                                Text(lang.text(zh: "正在检测…", en: "Testing…"))
                            }
                        } else {
                            Label(lang.text(zh: "测试全部端点", en: "Test All Endpoints"), systemImage: "checkmark.seal")
                        }
                    }
                    .buttonStyle(.geminiPrimaryCompact)
                    .disabled(store.isRunningPreflight)

                    Menu {
                        Button("/v1/responses") { copyToClipboard(store.curlResponsesTestCommand(), key: "curl-responses") }
                        Button("/v1/chat/completions") { copyToClipboard(buildCurlChatCommand(summary: summary), key: "curl-chat") }
                        Button("/v1/messages") { copyToClipboard(buildCurlMessagesCommand(summary: summary), key: "curl-messages") }
                    } label: {
                        Label(lang.text(zh: "测试命令", en: "Test curl"), systemImage: "terminal")
                    }
                    .buttonStyle(.geminiTonalCompact)

                    Spacer()
                }

                if let report = store.endpointPreflight {
                    preflightResultStrip(report: report, palette: palette)
                }
            }
        }
    }

    private func preflightResultStrip(report: EndpointPreflightReport, palette: GeminiPalette) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                ForEach(report.items) { item in
                    let tone = preflightTone(item.status)
                    HStack(spacing: 5) {
                        Circle()
                            .fill(tone.color(in: palette))
                            .frame(width: 6, height: 6)
                        Text(item.path)
                            .font(.system(size: 11, weight: .medium, design: .monospaced))
                            .foregroundStyle(palette.textPrimary)
                        Text(preflightStatusLabel(item.status))
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(tone.color(in: palette))
                        Text("\(item.latencyMs)ms")
                            .font(.system(size: 10.5, design: .monospaced))
                            .foregroundStyle(palette.textTertiary)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(palette.surfaceElevated, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .strokeBorder(palette.glassStroke, lineWidth: 0.6)
                    )
                    .help(item.detail)
                }
                Spacer(minLength: 4)
            }
            if let failed = report.items.first(where: { $0.status != .ok }), !failed.detail.isEmpty {
                Text("\(failed.path): \(failed.detail)")
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(palette.textSecondary)
                    .lineLimit(2)
                    .textSelection(.enabled)
            }
        }
        .padding(.top, 2)
    }

    private func preflightTone(_ status: PreflightStatus) -> StatusTone {
        switch status {
        case .ok: return .positive
        case .degraded: return .warning
        case .authError, .unreachable: return .negative
        }
    }

    private func preflightStatusLabel(_ status: PreflightStatus) -> String {
        switch status {
        case .ok: return lang.text(zh: "正常", en: "OK")
        case .degraded: return lang.text(zh: "降级", en: "Degraded")
        case .authError: return lang.text(zh: "鉴权失败", en: "Auth Error")
        case .unreachable: return lang.text(zh: "不可达", en: "Unreachable")
        }
    }

    private func buildCurlChatCommand(summary: GatewayEndpointSummary) -> String {
        let key = store.apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        let authLine = key.isEmpty ? "" : "  -H \"Authorization: Bearer \(key)\" \\\n"
        return """
        curl -sS \(summary.openAIBaseURL)/chat/completions \\
          -H "Content-Type: application/json" \\
        \(authLine)  -d '{
            "model": "\(store.effectiveConnectModel)",
            "messages": [{"role": "user", "content": "ping"}]
          }'
        """
    }

    private func buildCurlMessagesCommand(summary: GatewayEndpointSummary) -> String {
        let key = store.apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        let authHeader = key.isEmpty ? "" : "  -H \"x-api-key: \(key)\" \\\n"
        return """
        curl -sS \(summary.anthropicBaseURL)/messages \\
          -H "Content-Type: application/json" \\
          -H "anthropic-version: 2023-06-01" \\
        \(authHeader)  -d '{
            "model": "\(store.effectiveConnectModel)",
            "max_tokens": 128,
            "messages": [{"role": "user", "content": "ping"}]
          }'
        """
    }
}
