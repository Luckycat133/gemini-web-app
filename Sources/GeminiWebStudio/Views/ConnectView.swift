import AppKit
import GeminiWebCoreKit
import SwiftUI

struct ConnectView: View {
    @Bindable var store: AppStore
    let openModules: () -> Void

    @State var copiedKey: String?
    @State var copyResetTask: Task<Void, Never>?
    @State var expandedClient: ConnectClientID?
    @State var draftLANEnabled = false
    @State var draftRequireAPIKey = false
    @State var draftLANKey = ""
    @State private var didSyncLANDraft = false
    @State private var lastSyncedLANEnabled = false
    @State private var lastSyncedLANKey = ""
    @Environment(\.colorScheme) var colorScheme
    @Environment(\.studioLang) var lang
    @Environment(\.accessibilityReduceMotion) var reduceMotion

    var body: some View {
        let palette = GeminiPalette(scheme: colorScheme)
        let summary = store.connectEndpointSummary
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                endpointsCard(summary: summary, palette: palette)
                clientsCard(palette: palette)
                lanSharingCard(palette: palette)
                genericClientCard(palette: palette)
            }
            .frame(maxWidth: 960, alignment: .leading).frame(maxWidth: .infinity)
            .padding(.horizontal, 28).padding(.top, 16).padding(.bottom, 28)
        }
        .task {
            await store.refreshClientConnections()
            syncLANDraftFromStore(force: !didSyncLANDraft)
        }
        .onChange(of: store.selectedConnectModel) { _, _ in Task { await store.refreshClientConnections() } }
        .onChange(of: store.gatewayBaseURL) { _, _ in Task { await store.refreshClientConnections() } }
        .onChange(of: store.apiKey) { _, newValue in
            Task { await store.refreshClientConnections() }
            let trimmed = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
            if !didSyncLANDraft || draftLANKey == lastSyncedLANKey {
                draftLANKey = trimmed
                draftRequireAPIKey = !trimmed.isEmpty
                lastSyncedLANKey = trimmed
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
        let currentKey = store.apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        draftLANEnabled = store.lanSharingEnabled
        draftLANKey = currentKey
        draftRequireAPIKey = !currentKey.isEmpty
        lastSyncedLANEnabled = store.lanSharingEnabled
        lastSyncedLANKey = currentKey
        didSyncLANDraft = true
    }

    private func endpointsCard(summary: GatewayEndpointSummary, palette: GeminiPalette) -> some View {
        SectionCard(
            title: lang.text(zh: "接口参数与默认模型", en: "Endpoints & Default Model"),
            trailing: {
                StatusBadge(text: store.isGatewayOnline ? lang.text(zh: "网关在线", en: "Online") : lang.text(zh: "网关离线", en: "Gateway Offline"), tone: store.isGatewayOnline ? .positive : .warning)
            }
        ) {
            VStack(alignment: .leading, spacing: 10) {
                compactCopyRow(id: "openai-base", label: "OpenAI / Responses", value: summary.openAIBaseURL, palette: palette)
                compactCopyRow(id: "anthropic-base", label: "Anthropic", value: summary.anthropicBaseURL, palette: palette)
                compactCopyRow(id: "api-key", label: "API Key", value: summary.apiKeyPlaceholder, palette: palette)
                Divider().overlay(palette.dividerSubtle).padding(.vertical, 2)

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(summary.models, id: \.self) { model in
                            let selected = store.effectiveConnectModel == model
                            Button { store.selectedConnectModel = model } label: {
                                Text(model).font(.system(size: 11.5, weight: selected ? .semibold : .regular, design: .monospaced))
                                    .foregroundStyle(selected ? palette.onPrimary : palette.textPrimary)
                                    .padding(.horizontal, 10).padding(.vertical, 5)
                                    .background(selected ? palette.primaryFill : palette.surfaceChip, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                            }.buttonStyle(.plain)
                        }
                    }
                }

                HStack(spacing: 8) {
                    Button { Task { await store.runEndpointPreflight() } } label: {
                        if store.isRunningPreflight {
                            HStack(spacing: 6) { ProgressView().controlSize(.mini); Text(lang.text(zh: "正在检测…", en: "Testing…")) }
                        } else {
                            Label(lang.text(zh: "测试全部端点", en: "Test All Endpoints"), systemImage: "checkmark.seal")
                        }
                    }.buttonStyle(.geminiPrimaryCompact).disabled(store.isRunningPreflight)

                    Menu {
                        Button("/v1/responses") { copyToClipboard(store.curlResponsesTestCommand(), key: "curl-responses") }
                        Button("/v1/chat/completions") { copyToClipboard(buildCurlCommand(summary: summary, anthropic: false), key: "curl-chat") }
                        Button("/v1/messages") { copyToClipboard(buildCurlCommand(summary: summary, anthropic: true), key: "curl-messages") }
                    } label: {
                        Label(lang.text(zh: "测试命令", en: "Test curl"), systemImage: "terminal")
                    }.buttonStyle(.geminiTonalCompact)
                    Spacer()
                }

                if let report = store.endpointPreflight { preflightResultStrip(report: report, palette: palette) }
            }
        }
    }

    private func preflightResultStrip(report: EndpointPreflightReport, palette: GeminiPalette) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                ForEach(report.items) { item in
                    let tone: StatusTone = item.status == .ok ? .positive : (item.status == .degraded ? .warning : .negative)
                    let label = switch item.status {
                    case .ok: lang.text(zh: "正常", en: "OK")
                    case .degraded: lang.text(zh: "降级", en: "Degraded")
                    case .authError: lang.text(zh: "鉴权失败", en: "Auth Error")
                    case .unreachable: lang.text(zh: "不可达", en: "Unreachable")
                    }
                    HStack(spacing: 5) {
                        Circle().fill(tone.color(in: palette)).frame(width: 6, height: 6)
                        Text(item.path).font(.system(size: 11, weight: .medium, design: .monospaced)).foregroundStyle(palette.textPrimary)
                        Text(label).font(.system(size: 10.5, weight: .semibold)).foregroundStyle(tone.color(in: palette))
                        Text("\(item.latencyMs)ms").font(.system(size: 10.5, design: .monospaced)).foregroundStyle(palette.textTertiary)
                    }
                    .padding(.horizontal, 8).padding(.vertical, 4).studioSurface(palette, cornerRadius: 7, lineWidth: 0.6).help(item.detail)
                }
                Spacer(minLength: 4)
            }
            if let failed = report.items.first(where: { $0.status != .ok }), !failed.detail.isEmpty {
                Text("\(failed.path): \(failed.detail)").font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(palette.textSecondary).lineLimit(2).textSelection(.enabled)
            }
        }.padding(.top, 2)
    }

    private func buildCurlCommand(summary: GatewayEndpointSummary, anthropic: Bool) -> String {
        let key = store.apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        if anthropic {
            let auth = key.isEmpty ? "" : "  -H \"x-api-key: \(key)\" \\\n"
            return "curl -sS \(summary.anthropicBaseURL)/messages \\\n  -H \"Content-Type: application/json\" \\\n  -H \"anthropic-version: 2023-06-01\" \\\n\(auth)  -d '{\"model\": \"\(store.effectiveConnectModel)\", \"max_tokens\": 128, \"messages\": [{\"role\": \"user\", \"content\": \"ping\"}]}'"
        }
        let auth = key.isEmpty ? "" : "  -H \"Authorization: Bearer \(key)\" \\\n"
        return "curl -sS \(summary.openAIBaseURL)/chat/completions \\\n  -H \"Content-Type: application/json\" \\\n\(auth)  -d '{\"model\": \"\(store.effectiveConnectModel)\", \"messages\": [{\"role\": \"user\", \"content\": \"ping\"}]}'"
    }
}
