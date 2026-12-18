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
    @Environment(\.studioLang) private var lang

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                GeminiPageHeader(
                    title: lang.text(zh: "调度与队列", en: "Queue & Scheduler"),
                    subtitle: lang.text(
                        zh: "通过 PATCH /v1/gateway/config 实时调整并发通道与 FIFO 调度，无需重启服务。",
                        en: "Live concurrency lanes and FIFO scheduling updated via PATCH /v1/gateway/config without restarting."
                    )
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
            title: lang.text(zh: "并发与队列策略", en: "Concurrency & Queue Policy"),
            subtitle: lang.text(
                zh: "更改立即生效，不会中断活跃的流式请求。",
                en: "Changes apply live without dropping active streams."
            ),
            trailing: {
                HStack(spacing: 8) {
                    Button(lang.text(zh: "重置", en: "Reset")) {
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
                            Text(lang.text(zh: "实时应用", en: "Apply Live"))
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
                            Text(lang.text(zh: "最大并发数", en: "Max Concurrency"))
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
                        Text(
                            lang.text(
                                zh: "hydrogen 与 auto 共享开放槽位；neon（默认 3）与 carbon（默认 2）运行在独立的按模型并发通道中。",
                                en: "hydrogen & auto share open slots while neon (default 3) and carbon (default 2) run in dedicated per-model lanes."
                            )
                        )
                        .font(.system(size: 12))
                        .foregroundStyle(palette.textTertiary)
                    }
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(palette.surfaceElevated, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 20, style: .continuous)
                            .strokeBorder(palette.glassStroke, lineWidth: 0.5)
                    )

                    VStack(alignment: .leading, spacing: 10) {
                        Toggle(lang.text(zh: "无界 FIFO 队列", en: "Unbounded FIFO Queue"), isOn: $draftUnboundedQueue)
                            .font(.system(size: 13.5, weight: .medium))
                            .foregroundStyle(palette.textPrimary)
                        if !draftUnboundedQueue {
                            HStack {
                                Text(lang.text(zh: "最大队列长度", en: "Max Queue Size"))
                                    .font(.system(size: 12.5))
                                    .foregroundStyle(palette.textSecondary)
                                Spacer()
                                Stepper("\(draftMaxQueue)", value: $draftMaxQueue, in: 0...1000, step: 5)
                                    .monospacedDigit()
                            }
                        } else {
                            Text(
                                lang.text(
                                    zh: "新请求按 FIFO 顺序平滑排队等待，避免出现 429 过载拒绝。",
                                    en: "Incoming requests wait cleanly in FIFO order with zero 429 overload rejections."
                                )
                            )
                            .font(.system(size: 12))
                            .foregroundStyle(palette.textTertiary)
                        }
                    }
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(palette.surfaceElevated, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 20, style: .continuous)
                            .strokeBorder(palette.glassStroke, lineWidth: 0.5)
                    )
                }

                HStack(spacing: 14) {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 10) {
                            Text(lang.text(zh: "排队超时（秒）", en: "Queue Timeout (s)"))
                                .font(.system(size: 13.5, weight: .medium))
                                .foregroundStyle(palette.textSecondary)
                            TextField("0", text: $draftTimeoutText)
                                .textFieldStyle(.plain)
                                .font(.system(size: 13.5, design: .monospaced))
                                .foregroundStyle(palette.textPrimary)
                                .monospacedDigit()
                                .padding(.horizontal, 12)
                                .padding(.vertical, 7)
                                .frame(width: 78)
                                .background(palette.surfaceElevated, in: Capsule())
                                .overlay(
                                    Capsule()
                                        .strokeBorder(palette.glassStroke, lineWidth: 0.5)
                                )
                            Text(lang.text(zh: "0 = 不限等待时间", en: "0 = unlimited wait"))
                                .font(.system(size: 12))
                                .foregroundStyle(palette.textTertiary)
                        }
                        if parsedTimeout == nil {
                            Text(lang.text(zh: "请输入 0 到 3600 之间的有效数字", en: "Enter a valid number between 0 and 3600"))
                                .font(.system(size: 11.5))
                                .foregroundStyle(palette.warning)
                        }
                    }
                    Spacer()
                    if let cfg = store.runtimeConfig {
                        HStack(spacing: 8) {
                            StatusBadge(
                                text: cfg.temporaryChat
                                    ? lang.text(zh: "临时对话 已开", en: "Temp Chat ON")
                                    : lang.text(zh: "临时对话 已关", en: "Temp Chat OFF"),
                                tone: cfg.temporaryChat ? .positive : .neutral
                            )
                            StatusBadge(text: formatTTL(cfg.promptCacheTTLSeconds), tone: .accent)
                                .help(lang.text(zh: "提示词缓存存活时间", en: "Prompt cache TTL"))
                            StatusBadge(
                                text: cfg.processSessionModels.isEmpty
                                    ? lang.text(zh: "进程会话 无", en: "PS None")
                                    : lang.text(zh: "进程会话 \(cfg.processSessionModels.count) 模型", en: "PS \(cfg.processSessionModels.count) models"),
                                tone: .neutral
                            )
                            .help(
                                cfg.processSessionModels.isEmpty
                                    ? lang.text(zh: "未启用常驻进程会话模型", en: "No persistent process-session models")
                                    : cfg.processSessionModels.joined(separator: ", ")
                            )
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
            title: lang.text(zh: "实时请求队列", en: "Live Request Queue"),
            subtitle: lang.text(zh: "每 2 秒自动刷新", en: "Auto-refreshed every 2 seconds"),
            trailing: {
                if let conc = store.queue?.concurrency {
                    HStack(spacing: 8) {
                        StatusBadge(
                            text: lang.text(zh: "运行中 \(conc.active)/\(conc.max)", en: "Active \(conc.active)/\(conc.max)"),
                            tone: conc.active > 0 ? .positive : .neutral
                        )
                        StatusBadge(
                            text: lang.text(zh: "排队中 \(conc.queued)", en: "Queued \(conc.queued)"),
                            tone: conc.queued > 0 ? .accent : .neutral
                        )
                    }
                }
            }
        ) {
            if running.isEmpty && queued.isEmpty {
                GeminiStatusRow(
                    title: lang.text(zh: "队列空闲", en: "Queue Idle"),
                    detail: lang.text(
                        zh: "当前没有正在运行或在 FIFO 队列中等待的请求。",
                        en: "No requests are currently running or waiting in the FIFO queue."
                    ),
                    tone: .positive
                )
            } else {
                VStack(alignment: .leading, spacing: 12) {
                    if !running.isEmpty {
                        Text(lang.text(zh: "运行中 (\(running.count))", en: "Running (\(running.count))"))
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(palette.textTertiary)
                        ForEach(running) { item in
                            queueRow(item: item, position: nil, palette: palette)
                        }
                    }
                    if !queued.isEmpty {
                        Text(lang.text(zh: "FIFO 排队中 (\(queued.count))", en: "Queued FIFO (\(queued.count))"))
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
        let thinkingLabel = item.thinkingLevel.isEmpty
            ? lang.text(zh: "默认", en: "default")
            : item.thinkingLevel
        return HStack(spacing: 12) {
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
                text: item.model.isEmpty ? lang.text(zh: "未知", en: "unknown") : item.model,
                tone: item.state == "running" ? .positive : .accent
            )
            VStack(alignment: .leading, spacing: 2) {
                Text(item.endpoint.isEmpty ? lang.text(zh: "/v1/messages（重试）", en: "/v1/messages (retry)") : item.endpoint)
                    .font(.system(size: 13.5, weight: .medium))
                    .foregroundStyle(palette.textPrimary)
                Text(
                    lang.text(
                        zh: "\(item.id) · 思考深度：\(thinkingLabel)",
                        en: "\(item.id) · thinking: \(thinkingLabel)"
                    )
                )
                .font(.system(size: 11.5))
                .foregroundStyle(palette.textTertiary)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                if item.state == "running" {
                    Text(lang.text(zh: "已运行 \(Formatters.duration(ms: item.elapsedMs))", en: "Running \(Formatters.duration(ms: item.elapsedMs))"))
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(palette.textPrimary)
                        .monospacedDigit()
                }
                Text(lang.text(zh: "已等待 \(Formatters.duration(ms: item.waitMs))", en: "Waited \(Formatters.duration(ms: item.waitMs))"))
                    .font(.system(size: 11.5))
                    .foregroundStyle(palette.textSecondary)
                    .monospacedDigit()
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(palette.surfaceElevated, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(palette.glassStroke, lineWidth: 0.5)
        )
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
