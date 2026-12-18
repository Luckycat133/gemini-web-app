import GeminiWebCoreKit
import SwiftUI

struct QueueSchedulerView: View {
    @Bindable var store: AppStore
    @State private var draftMaxConcurrency: Int = 2
    @State private var draftUnboundedQueue: Bool = true
    @State private var draftMaxQueue: Int = 32
    @State private var draftTimeoutText: String = "0"
    @State private var didHydrateFromServer: Bool = false
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                GeminiPageHeader(
                    title: "Queue & Scheduler",
                    subtitle: "Live concurrency lanes and FIFO scheduling updated via PATCH /v1/gateway/config without restarting."
                )

                schedulerConfigCard
                liveQueueCard
            }
            .padding(.horizontal, 28)
            .padding(.top, 8)
            .padding(.bottom, 32)
        }
        .onAppear {
            syncDraftFromStore(force: !didHydrateFromServer)
        }
        .onChange(of: store.gatewayBaseURL) { _, _ in
            didHydrateFromServer = false
            syncDraftFromStore(force: true)
        }
        .onChange(of: store.runtimeConfig) { _, _ in
            if !didHydrateFromServer {
                syncDraftFromStore(force: true)
            }
        }
    }

    private var parsedTimeout: Double? {
        let trimmed = draftTimeoutText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let value = Double(trimmed),
              value.isFinite,
              value >= 0
        else {
            return nil
        }
        return value
    }

    private var schedulerConfigCard: some View {
        let palette = GeminiPalette(scheme: colorScheme)
        return SectionCard(
            title: "Concurrency & Queue Policy",
            subtitle: "Changes apply live without dropping active streams.",
            trailing: {
                HStack(spacing: 8) {
                    Button("Reset") {
                        syncDraftFromStore(force: true)
                    }
                    .buttonStyle(.geminiTonal)
                    .disabled(store.isSavingConfig)

                    Button {
                        guard let parsed = parsedTimeout else { return }
                        Task {
                            let clampedTimeout = min(3600, max(0, parsed))
                            draftTimeoutText = clampedTimeout.truncatingRemainder(dividingBy: 1) == 0
                                ? String(Int(clampedTimeout))
                                : String(clampedTimeout)
                            let patch = GatewayConfigPatch(
                                maxConcurrency: draftMaxConcurrency,
                                maxQueue: draftUnboundedQueue ? nil : draftMaxQueue,
                                updateMaxQueue: true,
                                queueTimeoutSeconds: clampedTimeout
                            )
                            await store.updateGatewayConfig(patch)
                        }
                    } label: {
                        if store.isSavingConfig {
                            ProgressView().controlSize(.small)
                        } else {
                            Text("Apply Live")
                        }
                    }
                    .buttonStyle(.geminiPrimary)
                    .disabled(store.isSavingConfig || !store.isGatewayOnline || parsedTimeout == nil)
                }
            }
        ) {
            VStack(alignment: .leading, spacing: 18) {
                HStack(alignment: .top, spacing: 20) {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Text("Max Concurrency")
                                .font(.system(size: 13.5, weight: .medium))
                                .foregroundStyle(palette.textPrimary)
                            Spacer()
                            Text("\(draftMaxConcurrency)")
                                .font(.system(size: 18, weight: .light))
                                .monospacedDigit()
                                .foregroundStyle(palette.textPrimary)
                        }
                        HStack {
                            Slider(
                                value: Binding(
                                    get: { Double(draftMaxConcurrency) },
                                    set: { draftMaxConcurrency = Int($0.rounded()) }
                                ),
                                in: 1...16,
                                step: 1
                            )
                            .tint(palette.blue)
                            Stepper("", value: $draftMaxConcurrency, in: 1...16)
                                .labelsHidden()
                        }
                        Text("hydrogen & auto share open slots while neon (default 3) and carbon (default 2) run in dedicated per-model lanes.")
                            .font(.system(size: 12))
                            .foregroundStyle(palette.textTertiary)
                    }
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(palette.surfaceElevated, in: RoundedRectangle(cornerRadius: 20, style: .continuous))

                    VStack(alignment: .leading, spacing: 10) {
                        Toggle("Unbounded FIFO Queue", isOn: $draftUnboundedQueue)
                            .font(.system(size: 13.5, weight: .medium))
                            .foregroundStyle(palette.textPrimary)
                        if !draftUnboundedQueue {
                            HStack {
                                Text("Max Queue Size")
                                    .font(.system(size: 12.5))
                                    .foregroundStyle(palette.textSecondary)
                                Spacer()
                                Stepper("\(draftMaxQueue)", value: $draftMaxQueue, in: 0...1000, step: 5)
                                    .monospacedDigit()
                            }
                        } else {
                            Text("Incoming requests wait cleanly in FIFO order with zero 429 overload rejections.")
                                .font(.system(size: 12))
                                .foregroundStyle(palette.textTertiary)
                        }
                    }
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(palette.surfaceElevated, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                }

                HStack(spacing: 14) {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 10) {
                            Text("Queue Timeout (s)")
                                .font(.system(size: 13.5, weight: .medium))
                                .foregroundStyle(palette.textSecondary)
                            TextField("0", text: $draftTimeoutText)
                                .textFieldStyle(.plain)
                                .font(.system(size: 13.5, design: .monospaced))
                                .monospacedDigit()
                                .padding(.horizontal, 12)
                                .padding(.vertical, 7)
                                .frame(width: 78)
                                .background(palette.surfaceElevated, in: Capsule())
                            Text("0 = unlimited wait")
                                .font(.system(size: 12))
                                .foregroundStyle(palette.textTertiary)
                        }
                        if parsedTimeout == nil {
                            Text("Enter a valid number between 0 and 3600")
                                .font(.system(size: 11.5))
                                .foregroundStyle(palette.warning)
                        }
                    }
                    Spacer()
                    if let cfg = store.runtimeConfig {
                        HStack(spacing: 8) {
                            StatusBadge(text: cfg.temporaryChat ? "Temp Chat ON" : "Temp Chat OFF", tone: cfg.temporaryChat ? .positive : .neutral)
                            StatusBadge(text: formatTTL(cfg.promptCacheTTLSeconds), tone: .accent)
                            StatusBadge(
                                text: cfg.processSessionModels.isEmpty ? "PS None" : "PS \(cfg.processSessionModels.count) models",
                                tone: .neutral
                            )
                            .help(cfg.processSessionModels.joined(separator: ", "))
                        }
                    }
                }
            }
        }
    }

    private var liveQueueCard: some View {
        let palette = GeminiPalette(scheme: colorScheme)
        let running = store.queue?.running ?? []
        let queued = store.queue?.queued ?? []
        return SectionCard(
            title: "Live Request Queue",
            subtitle: "Auto-refreshed every 2 seconds",
            trailing: {
                if let conc = store.queue?.concurrency {
                    HStack(spacing: 8) {
                        StatusBadge(text: "Active \(conc.active)/\(conc.max)", tone: conc.active > 0 ? .positive : .neutral)
                        StatusBadge(text: "Queued \(conc.queued)", tone: conc.queued > 0 ? .accent : .neutral)
                    }
                }
            }
        ) {
            if running.isEmpty && queued.isEmpty {
                GeminiStatusRow(
                    title: "Queue Idle",
                    detail: "No requests are currently running or waiting in the FIFO queue.",
                    tone: .positive
                )
            } else {
                VStack(alignment: .leading, spacing: 12) {
                    if !running.isEmpty {
                        Text("Running (\(running.count))")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(palette.textTertiary)
                        ForEach(running) { item in
                            queueRow(item: item, position: nil, palette: palette)
                        }
                    }
                    if !queued.isEmpty {
                        Text("Queued FIFO (\(queued.count))")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(palette.textTertiary)
                        ForEach(Array(queued.enumerated()), id: \.element.id) { idx, item in
                            queueRow(item: item, position: idx + 1, palette: palette)
                        }
                    }
                }
            }
        }
    }

    private func queueRow(item: QueueItem, position: Int?, palette: GeminiPalette) -> some View {
        HStack(spacing: 12) {
            if let position {
                Text("#\(position)")
                    .font(.system(size: 12, weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(palette.textTertiary)
                    .frame(width: 28, alignment: .leading)
            } else {
                ProgressView()
                    .controlSize(.small)
                    .frame(width: 28)
            }
            StatusBadge(
                text: item.model.isEmpty ? "unknown" : item.model,
                tone: item.state == "running" ? .positive : .accent
            )
            VStack(alignment: .leading, spacing: 2) {
                Text(item.endpoint.isEmpty ? "/v1/messages (retry)" : item.endpoint)
                    .font(.system(size: 13.5, weight: .medium))
                    .foregroundStyle(palette.textPrimary)
                Text("\(item.id) · thinking: \(item.thinkingLevel.isEmpty ? "default" : item.thinkingLevel)")
                    .font(.system(size: 11.5))
                    .foregroundStyle(palette.textTertiary)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                if item.state == "running" {
                    Text("Running \(Formatters.duration(ms: item.elapsedMs))")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(palette.textPrimary)
                        .monospacedDigit()
                }
                Text("Waited \(Formatters.duration(ms: item.waitMs))")
                    .font(.system(size: 11.5))
                    .foregroundStyle(palette.textSecondary)
                    .monospacedDigit()
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(palette.surfaceElevated, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private func formatTTL(_ ttl: Int) -> String {
        if ttl < 60 { return "TTL \(ttl)s" }
        if ttl % 60 == 0 { return "TTL \(ttl / 60)m" }
        return "TTL \(ttl / 60)m \(ttl % 60)s"
    }

    private func syncDraftFromStore(force: Bool) {
        guard force, let cfg = store.runtimeConfig else { return }
        draftMaxConcurrency = cfg.maxConcurrency
        draftUnboundedQueue = (cfg.maxQueue == nil)
        draftMaxQueue = cfg.maxQueue ?? 32
        draftTimeoutText = cfg.queueTimeoutSeconds.truncatingRemainder(dividingBy: 1) == 0
            ? String(Int(cfg.queueTimeoutSeconds))
            : String(cfg.queueTimeoutSeconds)
        didHydrateFromServer = true
    }
}
