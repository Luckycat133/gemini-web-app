import AppKit
import GeminiWebCoreKit
import SwiftUI

struct OverviewView: View {
    @Bindable var store: AppStore
    let navigateTo: (SidebarDestination) -> Void
    @State private var copiedEndpoint: Bool = false
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.studioLang) var lang

    var body: some View {
        let palette = GeminiPalette(scheme: colorScheme)
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                heroSection(palette: palette)
                kpiGrid

                if let buckets = store.quota?.buckets, buckets.count > 1 {
                    quotaBucketsStrip(buckets: buckets, palette: palette)
                }

                if let health = store.health, health.isDegraded {
                    let reasons = health.degradedReasons ?? []
                    SectionCard(
                        title: lang.text(zh: "网关健康告警", en: "Gateway Health Attention"),
                        subtitle: degradedHealthSubtitle(health),
                        trailing: {
                            StatusBadge(text: lang.text(zh: "需关注", en: "Degraded"), tone: .warning)
                        }
                    ) {
                        if reasons.isEmpty {
                            Text(lang.text(zh: "网关当前返回状态「\(health.status)」。", en: "Gateway reported status \"\(health.status)\"."))
                                .font(.system(size: 13.5))
                                .foregroundStyle(palette.textSecondary)
                        } else {
                            HStack(spacing: 8) {
                                ForEach(reasons, id: \.self) { reason in
                                    StatusBadge(text: Self.localizedDegradedReason(reason, lang: lang), tone: .warning)
                                }
                            }
                        }
                    }
                }

                if let cooldowns = store.stats?.processSessionCooldowns, !cooldowns.isEmpty {
                    SectionCard(
                        title: lang.text(zh: "模型冷却中", en: "Active Model Cooldowns"),
                        subtitle: lang.text(zh: "触发上游限流后已短暂暂停自动重试", en: "Automatic retries briefly paused after upstream rate limits")
                    ) {
                        HStack(spacing: 8) {
                            ForEach(cooldowns.sorted(by: { $0.key < $1.key }), id: \.key) { model, secs in
                                StatusBadge(
                                    text: lang.text(zh: "\(model): \(secs) 秒", en: "\(model): \(secs)s"),
                                    tone: .warning
                                )
                            }
                        }
                    }
                }

                modelBreakdownCard(palette: palette)
            }
            .padding(.horizontal, 28)
            .padding(.top, 8)
            .padding(.bottom, 32)
        }
    }

    private func heroSection(palette: GeminiPalette) -> some View {
        let isDegraded = store.isGatewayOnline && (store.health?.isDegraded == true)
        let greetingTitle: String = {
            if !store.isGatewayOnline { return lang.text(zh: "本地网关已离线", en: "Local Gateway Offline") }
            if isDegraded { return lang.text(zh: "网关需要关注", en: "Gateway Needs Attention") }
            return "Gemini Web Studio"
        }()

        return VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(greetingTitle)
                    .font(.system(size: 26, weight: .semibold))
                    .foregroundStyle(palette.textStrong)
                Text(
                    lang.text(
                        zh: "本地 Anthropic & OpenAI 兼容网关，支持实时队列调度、模块编排与一键热更新。",
                        en: "Anthropic & OpenAI local gateway with real-time queue control, module orchestration, and one-click hot updates."
                    )
                )
                .font(.system(size: 13, weight: .regular))
                .foregroundStyle(palette.textSecondary)
            }

            // Signature Floating 28px Gemini Pill (glass surface + rim over aurora halo)
            GeminiHeroPill {
                HStack(spacing: 14) {
                    GeminiSparkleView(size: 22)

                    VStack(alignment: .leading, spacing: 2) {
                        Text(lang.text(zh: "控制平面与 API 地址", en: "Control Plane & API Endpoint"))
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(palette.textTertiary)
                        Text(store.gatewayBaseURL)
                            .font(.system(size: 15, weight: .regular, design: .monospaced))
                            .foregroundStyle(palette.textPrimary)
                            .textSelection(.enabled)
                    }

                    Spacer()

                    if let tier = store.quota?.tier, !tier.isEmpty {
                        StatusBadge(text: tier.uppercased(), tone: .accent)
                    }

                    Button {
                        navigateTo(.connect)
                    } label: {
                        Label(lang.text(zh: "接入应用", en: "Connect Apps"), systemImage: "cable.connector")
                    }
                    .buttonStyle(.geminiTonal)

                    Button {
                        Task { await store.testGatewayConnection(lang: lang) }
                    } label: {
                        if store.isTestingGateway {
                            HStack(spacing: 6) {
                                ProgressView().controlSize(.small)
                                Text(lang.text(zh: "检测中…", en: "Testing…"))
                            }
                        } else {
                            Label(lang.text(zh: "测试连通性", en: "Test Gateway"), systemImage: "waveform.path.ecg")
                        }
                    }
                    .buttonStyle(.geminiTonal)
                    .disabled(store.isTestingGateway)

                    Button {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(store.gatewayBaseURL, forType: .string)
                        copiedEndpoint = true
                        Task {
                            try? await Task.sleep(for: .seconds(1.8))
                            copiedEndpoint = false
                        }
                    } label: {
                        Label(
                            copiedEndpoint ? lang.text(zh: "已复制", en: "Copied") : lang.text(zh: "复制地址", en: "Copy URL"),
                            systemImage: copiedEndpoint ? "checkmark" : "doc.on.doc"
                        )
                    }
                    .buttonStyle(.geminiPrimary)
                }
            }

            gatewayAttentionBanner(palette: palette)
            permissionSetupBanner(palette: palette)
        }
    }

    private var kpiGrid: some View {
        let conc = store.queue?.concurrency ?? store.health?.concurrency
        let activeStr = conc.map { "\($0.active) / \($0.max)" } ?? "—"
        let concProgress: Double? = conc.map { $0.max > 0 ? Double($0.active) / Double($0.max) : 0 }
        let queueSub = conc.map { c in
            let cap = c.maxQueue.map { lang.text(zh: "上限 \($0)", en: "max \($0)") }
                ?? lang.text(zh: "无上限", en: "unbounded")
            return lang.text(zh: "排队 \(c.queued) · \(cap)", en: "\(c.queued) queued · \(cap)")
        } ?? lang.text(zh: "网关未连接", en: "Gateway unreachable")

        let stickyRate = store.stats.map { Formatters.percent($0.totals.stickyHitRate) } ?? "—"
        let stickyProgress = store.stats?.totals.stickyHitRate
        let stickySub = store.stats.map {
            lang.text(
                zh: "命中 \($0.sticky.hits) · 未命中 \($0.sticky.misses)",
                en: "\($0.sticky.hits) hits · \($0.sticky.misses) misses"
            )
        } ?? lang.text(zh: "暂无统计数据", en: "No stats yet")

        let primaryBucket = store.quota?.buckets.first
        let primaryIsAICredits: Bool = {
            if let primaryBucket { return primaryBucket.id == "ai_credits" }
            return store.quota?.aiCreditsRemaining != nil
        }()
        let quotaVal: String = {
            if let rem = primaryBucket?.remaining, let lim = primaryBucket?.limit {
                return "\(Formatters.tokens(rem)) / \(Formatters.tokens(lim))"
            }
            if let pct = primaryBucket?.usagePercentage {
                return lang.text(
                    zh: String(format: "已用 %.0f%%", pct),
                    en: String(format: "%.0f%% used", pct)
                )
            }
            if let rem = primaryBucket?.remaining {
                return "\(Formatters.tokens(rem))"
            }
            if let aiCredits = store.quota?.aiCreditsRemaining {
                return "\(Formatters.tokens(aiCredits))"
            }
            if let ok = store.quota?.ok {
                return ok ? lang.text(zh: "可用", en: "Available") : lang.text(zh: "不可用", en: "Unavailable")
            }
            return "—"
        }()
        let quotaProgress: Double? = {
            if let rem = primaryBucket?.remaining, let lim = primaryBucket?.limit, lim > 0 {
                return Double(rem) / Double(lim)
            }
            if let pct = primaryBucket?.usagePercentage {
                return max(0, min(1, 1.0 - (pct / 100.0)))
            }
            return nil
        }()
        let quotaSub: String = {
            if store.quota?.ok == false, let err = store.quota?.error, !err.isEmpty {
                return err
            }
            var parts: [String] = []
            if let pct = primaryBucket?.usagePercentage {
                parts.append(
                    lang.text(
                        zh: String(format: "已用 %.0f%%", pct),
                        en: String(format: "%.0f%% used", pct)
                    )
                )
            }
            if let reset = primaryBucket?.resetAt, !reset.isEmpty {
                parts.append(
                    lang.text(
                        zh: "重置 \(Formatters.shortReset(reset))",
                        en: "Reset \(Formatters.shortReset(reset))"
                    )
                )
            }
            if parts.isEmpty, let tier = store.quota?.tier, !tier.isEmpty {
                parts.append(tier.uppercased())
            }
            if parts.isEmpty, !primaryIsAICredits, let aiCredits = store.quota?.aiCreditsRemaining {
                parts.append("AI \(Formatters.tokens(aiCredits))")
            }
            return parts.isEmpty ? (store.quota?.error ?? lang.text(zh: "配额摘要", en: "Quota summary")) : parts.joined(separator: " · ")
        }()

        let uptimeText = store.stats.map {
            lang.text(zh: "运行 \(Formatters.uptime($0.uptimeSeconds))", en: "Up \(Formatters.uptime($0.uptimeSeconds))")
        } ?? lang.text(zh: "未连接", en: "Not connected")
        let isDegraded = store.isGatewayOnline && (store.health?.isDegraded == true)
        let gatewayValue = !store.isGatewayOnline
            ? lang.text(zh: "离线", en: "Offline")
            : (isDegraded ? lang.text(zh: "需关注", en: "Degraded") : lang.text(zh: "在线", en: "Online"))
        let gatewayTone: StatusTone = !store.isGatewayOnline ? .negative : (isDegraded ? .warning : .positive)
        let gatewaySubtitle: String = {
            if isDegraded, let reasons = store.health?.degradedReasons, !reasons.isEmpty {
                return reasons.map { Self.localizedDegradedReason($0, lang: lang) }.joined(separator: " · ")
            }
            return store.health.map { "v\($0.version) · \(uptimeText)" } ?? uptimeText
        }()

        return LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 4), spacing: 12) {
            KPICard(
                title: lang.text(zh: "本地网关", en: "Gateway"),
                value: gatewayValue,
                subtitle: gatewaySubtitle,
                symbol: "waveform.path.ecg",
                tone: gatewayTone
            )
            KPICard(
                title: lang.text(zh: "并发与队列", en: "Concurrency"),
                value: activeStr,
                subtitle: queueSub,
                symbol: "arrow.triangle.branch",
                tone: (conc?.queued ?? 0) > 0 ? .accent : .neutral,
                progress: concProgress
            )
            KPICard(
                title: lang.text(zh: "会话粘性缓存", en: "Sticky Cache"),
                value: stickyRate,
                subtitle: stickySub,
                symbol: "bolt",
                tone: .accent,
                progress: stickyProgress
            )
            KPICard(
                title: lang.text(zh: "账号配额", en: "Account Quota"),
                value: quotaVal,
                subtitle: quotaSub,
                symbol: "sparkles",
                tone: (store.quota?.ok ?? false) ? .positive : .warning,
                progress: quotaProgress
            )
        }
    }

    static func localizedDegradedReason(_ raw: String, lang: ResolvedStudioLanguage) -> String {
        switch raw.lowercased() {
        case "auth_expired", "cookie_expired", "auth_invalid":
            return lang.text(zh: "会话 Cookie 已失效", en: "Session Auth Expired")
        case "auth_missing", "cookie_missing":
            return lang.text(zh: "缺少会话凭据", en: "Missing Session Auth")
        case "client_uninitialized":
            return lang.text(zh: "上游客户端未初始化", en: "Client Uninitialized")
        case "stalled_request", "request_stalled", "request_slow":
            return lang.text(zh: "存在长耗时卡顿请求", en: "Slow / Stalled Request")
        case "queue_backlog", "high_queue_wait", "queue_wait_high":
            return lang.text(zh: "请求排队等待过长", en: "High Queue Wait")
        default:
            return raw
        }
    }

    static func localizedBucketLabel(_ raw: String, lang: ResolvedStudioLanguage) -> String {
        let lower = raw.lowercased()
        if lower == "5h window" || lower.contains("5h") {
            return lang.text(zh: "5 小时窗口", en: "5h Window")
        }
        if lower == "weekly" || lower.contains("week") {
            return lang.text(zh: "每周额度", en: "Weekly")
        }
        if lower == "ai credits" || lower.contains("credit") {
            return lang.text(zh: "AI 积分", en: "AI Credits")
        }
        return raw
    }

    private func degradedHealthSubtitle(_ health: GatewayHealth) -> String {
        var parts: [String] = []
        if let runMs = health.oldestRunningMs, runMs > 0 {
            parts.append(
                lang.text(
                    zh: "最长运行 \(Formatters.duration(ms: runMs))",
                    en: "oldest running \(Formatters.duration(ms: runMs))"
                )
            )
        }
        if let qMs = health.oldestQueuedMs, qMs > 0 {
            parts.append(
                lang.text(
                    zh: "最长排队 \(Formatters.duration(ms: qMs))",
                    en: "oldest queued \(Formatters.duration(ms: qMs))"
                )
            )
        }
        return parts.isEmpty
            ? lang.text(zh: "网关报告健康状态降级", en: "Gateway reported degraded health")
            : parts.joined(separator: " · ")
    }
}
