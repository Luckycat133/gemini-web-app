import GeminiWebCoreKit
import SwiftUI

struct QueueSchedulerView: View {
    @Bindable var store: AppStore
    var embedded: Bool = false
    @State private var draftMaxConcurrency: Int = 2
    @State private var draftUnboundedQueue: Bool = true
    @State private var draftMaxQueue: Int = 32
    @State private var draftTimeoutText: String = "0"
    @State private var didHydrateFromServer: Bool = false
    @Environment(\.colorScheme) var colorScheme
    @Environment(\.studioLang) var lang

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if !embedded {
                    GeminiPageHeader(
                        title: lang.text(zh: "调度与队列", en: "Queue & Scheduler"),
                        subtitle: lang.text(
                            zh: "通过 PATCH /v1/gateway/config 实时调整并发通道与 FIFO 调度，无需重启服务。",
                            en: "Live concurrency lanes and FIFO scheduling updated via PATCH /v1/gateway/config without restarting."
                        )
                    )
                }

                liveQueueCard
                schedulerConfigCard
            }
            .frame(maxWidth: 960, alignment: .leading)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 28)
            .padding(.top, 14)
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
            VStack(alignment: .leading, spacing: 0) {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text(lang.text(zh: "最大并发数", en: "Max Concurrency"))
                            .font(.system(size: 13.5, weight: .medium))
                            .foregroundStyle(palette.textPrimary)
                        Spacer()
                        StudioStepperControl(
                            value: Binding(
                                get: { Double(draftMaxConcurrency) },
                                set: { draftMaxConcurrency = Int($0.rounded()) }
                            ),
                            range: 1...16,
                            step: 1,
                            format: { String(format: "%d", Int($0.rounded())) }
                        )
                    }
                    Text(concurrencyLaneHelperText)
                        .font(.system(size: 12))
                        .foregroundStyle(palette.textTertiary)
                }
                .padding(.vertical, 12)

                Divider().overlay(palette.dividerSubtle)

                VStack(alignment: .leading, spacing: 8) {
                    StudioToggleRow(
                        title: lang.text(zh: "无界 FIFO 队列", en: "Unbounded FIFO Queue"),
                        isOn: $draftUnboundedQueue
                    )
                    if !draftUnboundedQueue {
                        HStack {
                            Text(lang.text(zh: "最大队列长度", en: "Max Queue Size"))
                                .font(.system(size: 12.5))
                                .foregroundStyle(palette.textSecondary)
                            Spacer()
                            StudioStepperControl(
                                value: Binding(
                                    get: { Double(draftMaxQueue) },
                                    set: { draftMaxQueue = Int($0.rounded()) }
                                ),
                                range: 0...1000,
                                step: 5,
                                format: { String(format: "%d", Int($0.rounded())) }
                            )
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
                .padding(.vertical, 12)

                Divider().overlay(palette.dividerSubtle)

                HStack(alignment: .center, spacing: 14) {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 10) {
                            Text(lang.text(zh: "排队超时（秒）", en: "Queue Timeout (s)"))
                                .font(.system(size: 13.5, weight: .medium))
                                .foregroundStyle(palette.textSecondary)
                            StudioTextField(placeholder: "0", text: $draftTimeoutText, monospaced: true)
                                .frame(width: 96)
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
                .padding(.top, 12)
            }
        }
    }

    private var concurrencyLaneHelperText: String {
        if let limits = store.runtimeConfig?.modelConcurrencyLimits, !limits.isEmpty {
            let formatted = limits
                .sorted(by: { $0.key < $1.key })
                .map { "\($0.key) \($0.value)" }
                .joined(separator: " · ")
            return lang.text(
                zh: "helium 与 auto 共享开放槽位；当前按模型并发通道上限：\(formatted)。",
                en: "helium & auto share open slots; active per-model lane limits: \(formatted)."
            )
        }
        return lang.text(
            zh: "helium 与 auto 共享开放槽位；neon（默认 3）与 carbon（默认 2）运行在独立的按模型并发通道中。",
            en: "helium & auto share open slots while neon (default 3) and carbon (default 2) run in dedicated per-model lanes."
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
