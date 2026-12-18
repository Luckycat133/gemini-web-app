import GeminiWebCoreKit
import SwiftUI

struct QueueSchedulerView: View {
    @Bindable var store: AppStore
    @State private var draftMaxConcurrency: Int = 2
    @State private var draftUnboundedQueue: Bool = true
    @State private var draftMaxQueue: Int = 32
    @State private var draftTimeoutText: String = "0"
    @State private var didHydrateFromServer: Bool = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                schedulerConfigCard
                liveQueueCard
            }
            .padding(.horizontal, 24)
            .padding(.top, 6)
            .padding(.bottom, 28)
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
        SectionCard(
            title: "Live Concurrency & Queue Policy",
            subtitle: "Updates take effect immediately via PATCH /v1/gateway/config without restarting the gateway or dropping active requests.",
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
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 24) {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text("Max Concurrency")
                                .font(.callout.weight(.medium))
                            Spacer()
                            Text("\(draftMaxConcurrency)")
                                .font(.callout.weight(.semibold))
                                .monospacedDigit()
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
                            Stepper("", value: $draftMaxConcurrency, in: 1...16)
                                .labelsHidden()
                        }
                        Text("hydrogen/auto share open slots while neon (default 3) and carbon (default 2) run in per-model concurrency lanes.")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity)

                    Divider().frame(height: 60)

                    VStack(alignment: .leading, spacing: 6) {
                        Toggle("Unbounded FIFO Queue", isOn: $draftUnboundedQueue)
                            .font(.callout.weight(.medium))
                        if !draftUnboundedQueue {
                            HStack {
                                Text("Max Queue Size")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                Spacer()
                                Stepper("\(draftMaxQueue)", value: $draftMaxQueue, in: 0...1000, step: 5)
                                    .monospacedDigit()
                            }
                        } else {
                            Text("Requests wait in FIFO order without 429 overload rejections.")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .frame(maxWidth: .infinity)
                }

                Divider()

                HStack(spacing: 16) {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 8) {
                            Text("Queue Timeout (s)")
                                .font(.callout)
                            TextField("0", text: $draftTimeoutText)
                                .textFieldStyle(.roundedBorder)
                                .frame(width: 80)
                                .monospacedDigit()
                            Text("(0 = no wait limit)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        if parsedTimeout == nil {
                            Text("Enter a valid non-negative number (0–3600)")
                                .font(.caption2)
                                .foregroundStyle(.orange)
                        }
                    }
                    Spacer()
                    if let cfg = store.runtimeConfig {
                        HStack(spacing: 8) {
                            StatusBadge(text: cfg.temporaryChat ? "Temp Chat: ON" : "Temp Chat: OFF", tone: cfg.temporaryChat ? .positive : .neutral)
                            StatusBadge(text: formatTTL(cfg.promptCacheTTLSeconds), tone: .accent)
                            StatusBadge(
                                text: cfg.processSessionModels.isEmpty ? "PS None" : "PS \(cfg.processSessionModels.joined(separator: "/"))",
                                tone: .neutral
                            )
                        }
                    }
                }
            }
        }
    }

    private var liveQueueCard: some View {
        let running = store.queue?.running ?? []
        let queued = store.queue?.queued ?? []
        return SectionCard(
            title: "Live Request Queue",
            subtitle: "Refreshed automatically every 2 seconds",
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
                HStack(spacing: 10) {
                    Image(systemName: "checkmark.circle")
                        .foregroundStyle(.green)
                    Text("Gateway queue is idle — no running or waiting requests.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                .padding(.vertical, 12)
            } else {
                VStack(alignment: .leading, spacing: 14) {
                    if !running.isEmpty {
                        Text("Running (\(running.count))")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                        ForEach(running) { item in
                            queueRow(item: item, position: nil)
                        }
                    }
                    if !queued.isEmpty {
                        Text("Queued FIFO (\(queued.count))")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                        ForEach(Array(queued.enumerated()), id: \.element.id) { idx, item in
                            queueRow(item: item, position: idx + 1)
                        }
                    }
                }
            }
        }
    }

    private func queueRow(item: QueueItem, position: Int?) -> some View {
        HStack(spacing: 12) {
            if let position {
                Text("#\(position)")
                    .font(.caption.weight(.bold))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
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
                    .font(.callout.weight(.medium))
                Text("\(item.id) · thinking: \(item.thinkingLevel.isEmpty ? "default" : item.thinkingLevel)")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                if item.state == "running" {
                    Text("Running \(Formatters.duration(ms: item.elapsedMs))")
                        .font(.callout.weight(.semibold))
                        .monospacedDigit()
                }
                Text("Waited \(Formatters.duration(ms: item.waitMs))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
        }
        .padding(12)
        .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private func formatTTL(_ ttl: Int) -> String {
        if ttl < 60 {
            return "TTL \(ttl)s"
        }
        if ttl % 60 == 0 {
            return "TTL \(ttl / 60)m"
        }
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
