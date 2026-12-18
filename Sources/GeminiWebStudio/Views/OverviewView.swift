import AppKit
import GeminiWebCoreKit
import SwiftUI

struct OverviewView: View {
    @Bindable var store: AppStore
    let navigateTo: (SidebarDestination) -> Void
    @State private var copiedEndpoint: Bool = false
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.studioLang) private var lang

    var body: some View {
        let palette = GeminiPalette(scheme: colorScheme)
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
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
                                    StatusBadge(text: reason, tone: .warning)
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
                quickActionsRow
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

        return VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 6) {
                Text(greetingTitle)
                    .font(.system(size: 32, weight: .light))
                    .foregroundStyle(palette.textPrimary)
                Text(
                    lang.text(
                        zh: "本地 Anthropic & OpenAI 兼容网关，支持实时队列调度、模块编排与一键热更新。",
                        en: "Anthropic & OpenAI local gateway with real-time queue control, module orchestration, and one-click hot updates."
                    )
                )
                .font(.system(size: 14.5, weight: .regular))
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
                        Task { await store.testGatewayConnection(isChinese: lang.isChinese) }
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

            permissionSetupBanner(palette: palette)
        }
    }

    @ViewBuilder
    private func permissionSetupBanner(palette: GeminiPalette) -> some View {
        let axOK = store.permissions?.accessibilityTrusted ?? store.isPermissionGranted(.accessibility)
        let fdaOK = store.permissions?.chromeCookiesReadable ?? store.isPermissionGranted(.fullDiskAccess)
        if !axOK || !fdaOK {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .top, spacing: 14) {
                    Image(systemName: "shield.lefthalf.filled.badge.checkmark")
                        .font(.system(size: 22))
                        .foregroundStyle(palette.blue)
                        .padding(.top, 1)

                    VStack(alignment: .leading, spacing: 4) {
                        Text(
                            lang.text(
                                zh: "完成 macOS 权限批准，永久固定原生自动批准（无需 cua-driver）",
                                en: "Complete macOS permission setup for native auto-approval (no cua-driver)"
                            )
                        )
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(palette.textPrimary)

                        Text(
                            lang.text(
                                zh: "点击按钮将打开系统设置并在底部停靠拖拽条，直接向上拖入列表即可。",
                                en: "Clicking opens System Settings with a docked bottom drag bar — just drag straight up into the list."
                            )
                        )
                        .font(.system(size: 12.5, weight: .regular))
                        .foregroundStyle(palette.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 0)
                }

                HStack(spacing: 8) {
                    StatusBadge(
                        text: axOK
                            ? lang.text(zh: "辅助功能 ✓", en: "Accessibility ✓")
                            : lang.text(zh: "辅助功能 待批准", en: "Accessibility Pending"),
                        tone: axOK ? .positive : .warning
                    )
                    StatusBadge(
                        text: fdaOK
                            ? lang.text(zh: "完全磁盘访问 ✓", en: "Full Disk Access ✓")
                            : lang.text(zh: "完全磁盘访问 待批准", en: "Full Disk Access Pending"),
                        tone: fdaOK ? .positive : .neutral
                    )

                    Spacer(minLength: 8)

                    if !axOK {
                        Button {
                            PermissionGuideWindowController.shared.present(kind: .accessibility, store: store)
                        } label: {
                            Label(lang.text(zh: "批准辅助功能", en: "Grant Accessibility"), systemImage: "hand.draw")
                        }
                        .buttonStyle(.geminiPrimaryCompact)
                    }

                    if !fdaOK {
                        Button {
                            PermissionGuideWindowController.shared.present(kind: .fullDiskAccess, store: store)
                        } label: {
                            Label(lang.text(zh: "批准完全磁盘访问", en: "Grant Full Disk Access"), systemImage: "hand.draw")
                        }
                        .buttonStyle(.geminiPrimaryCompact)
                    }
                }
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 14)
            .background(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .fill(palette.surface)
                    .shadow(color: palette.cardShadowColor, radius: 12, x: 0, y: 3)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .strokeBorder(palette.glassStroke, lineWidth: 0.6)
            )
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
                return reasons.joined(separator: " · ")
            }
            return store.health.map { "v\($0.version) · \(uptimeText)" } ?? uptimeText
        }()

        return LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 14), count: 4), spacing: 14) {
            MetricCard(
                title: lang.text(zh: "本地网关", en: "Gateway"),
                value: gatewayValue,
                subtitle: gatewaySubtitle,
                symbol: "waveform.path.ecg",
                tone: gatewayTone
            )
            MetricCard(
                title: lang.text(zh: "并发与队列", en: "Concurrency"),
                value: activeStr,
                subtitle: queueSub,
                symbol: "arrow.triangle.branch",
                tone: (conc?.queued ?? 0) > 0 ? .accent : .neutral,
                progress: concProgress
            )
            MetricCard(
                title: lang.text(zh: "会话粘性缓存", en: "Sticky Cache"),
                value: stickyRate,
                subtitle: stickySub,
                symbol: "bolt",
                tone: .accent,
                progress: stickyProgress
            )
            MetricCard(
                title: lang.text(zh: "账号配额", en: "Account Quota"),
                value: quotaVal,
                subtitle: quotaSub,
                symbol: "sparkles",
                tone: (store.quota?.ok ?? false) ? .positive : .warning,
                progress: quotaProgress
            )
        }
    }

    private func quotaBucketsStrip(buckets: [QuotaBucket], palette: GeminiPalette) -> some View {
        HStack(spacing: 12) {
            ForEach(buckets.prefix(4)) { bucket in
                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 6) {
                        Text(Self.localizedBucketLabel(bucket.label, isChinese: lang.isChinese))
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(palette.textSecondary)
                            .lineLimit(1)
                        Spacer()
                        if let pct = bucket.usagePercentage {
                            Text(String(format: "%.0f%%", pct))
                                .font(.system(size: 11.5, weight: .medium))
                                .monospacedDigit()
                                .foregroundStyle(pct > 85 ? palette.warning : palette.textTertiary)
                        }
                    }
                    HStack(spacing: 6) {
                        if let rem = bucket.remaining, let lim = bucket.limit {
                            Text("\(Formatters.tokens(rem)) / \(Formatters.tokens(lim))")
                                .font(.system(size: 13.5, weight: .medium))
                                .monospacedDigit()
                                .foregroundStyle(palette.textPrimary)
                        } else if let rem = bucket.remaining {
                            Text(lang.text(zh: "\(Formatters.tokens(rem)) 额度", en: "\(Formatters.tokens(rem)) credits"))
                                .font(.system(size: 13.5, weight: .medium))
                                .monospacedDigit()
                                .foregroundStyle(palette.textPrimary)
                        }
                        Spacer()
                        if let reset = bucket.resetAt, !reset.isEmpty {
                            Text(Formatters.shortReset(reset))
                                .font(.system(size: 11))
                                .foregroundStyle(palette.textTertiary)
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .fill(palette.surface)
                        .shadow(color: palette.cardShadowColor, radius: 10, x: 0, y: 2)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .strokeBorder(palette.glassStroke, lineWidth: 0.6)
                )
            }
        }
    }

    private func modelBreakdownCard(palette: GeminiPalette) -> some View {
        SectionCard(
            title: lang.text(zh: "模型遥测与延迟", en: "Model Telemetry & Latency"),
            subtitle: lang.text(
                zh: "仅在内存中统计会话指标，不记录提示词或 Cookie",
                en: "In-memory session counters with zero prompt or cookie logging"
            ),
            trailing: {
                if let totals = store.stats?.totals {
                    StatusBadge(
                        text: lang.text(
                            zh: "\(totals.requestsTotal) 次请求 · 均值 \(Formatters.duration(ms: totals.avgLatencyMs))",
                            en: "\(totals.requestsTotal) req · avg \(Formatters.duration(ms: totals.avgLatencyMs))"
                        ),
                        tone: .neutral
                    )
                }
            }
        ) {
            if let byModel = store.stats?.byModel, !byModel.isEmpty {
                let maxReqs = max(1, byModel.values.map(\.requestsTotal).max() ?? 1)
                VStack(spacing: 16) {
                    ForEach(byModel.sorted(by: { $0.key < $1.key }), id: \.key) { model, counters in
                        VStack(alignment: .leading, spacing: 8) {
                            HStack(spacing: 10) {
                                Text(model.lowercased().hasPrefix("gemini-") ? model : "gemini-4-\(model)")
                                    .font(.system(size: 14, weight: .medium))
                                    .foregroundStyle(palette.textPrimary)
                                StatusBadge(
                                    text: lang.text(
                                        zh: "成功 \(counters.requestsOK) · 失败 \(counters.requestsFailed)",
                                        en: "\(counters.requestsOK) ok · \(counters.requestsFailed) err"
                                    ),
                                    tone: counters.requestsFailed == 0 ? .positive : .warning
                                )
                                Spacer()
                                Text(
                                    lang.text(
                                        zh: "均值 \(Formatters.duration(ms: counters.avgLatencyMs))",
                                        en: "avg \(Formatters.duration(ms: counters.avgLatencyMs))"
                                    )
                                )
                                .font(.system(size: 12.5))
                                .monospacedDigit()
                                .foregroundStyle(palette.textSecondary)
                                Text(
                                    lang.text(
                                        zh: "输入 \(Formatters.tokens(counters.inputTokensEst)) · 输出 \(Formatters.tokens(counters.outputTokensEst)) · 缓存 \(Formatters.tokens(counters.cachedTokensEst))",
                                        en: "in \(Formatters.tokens(counters.inputTokensEst)) · out \(Formatters.tokens(counters.outputTokensEst)) · cached \(Formatters.tokens(counters.cachedTokensEst))"
                                    )
                                )
                                .font(.system(size: 12))
                                .monospacedDigit()
                                .foregroundStyle(palette.textTertiary)
                            }
                            GeometryReader { geo in
                                let fraction = CGFloat(counters.requestsTotal) / CGFloat(maxReqs)
                                ZStack(alignment: .leading) {
                                    Capsule()
                                        .fill(palette.surfaceChip)
                                    Capsule()
                                        .fill(modelColor(model, palette: palette))
                                        .frame(width: max(10, geo.size.width * fraction))
                                }
                            }
                            .frame(height: 6)
                        }
                    }
                }
            } else {
                Text(
                    lang.text(
                        zh: "本次网关会话尚无已完成的请求记录。",
                        en: "No completed requests recorded yet in this gateway session."
                    )
                )
                .font(.system(size: 13.5))
                .foregroundStyle(palette.textSecondary)
                .padding(.vertical, 6)
            }
        }
    }

    private var quickActionsRow: some View {
        HStack(spacing: 10) {
            Button {
                navigateTo(.queue)
            } label: {
                Label(lang.text(zh: "调度与队列", en: "Queue & Concurrency"), systemImage: "slider.horizontal.3")
            }
            .buttonStyle(.geminiTonal)

            Button {
                navigateTo(.modules)
            } label: {
                Label(lang.text(zh: "模块管理", en: "Modules"), systemImage: "shippingbox")
            }
            .buttonStyle(.geminiTonal)

            Button {
                navigateTo(.logs)
            } label: {
                Label(lang.text(zh: "查看日志", en: "Inspect Logs"), systemImage: "text.alignleft")
            }
            .buttonStyle(.geminiTonal)

            Button {
                navigateTo(.permissions)
            } label: {
                Label(lang.text(zh: "更新与权限", en: "Updates & Auth"), systemImage: "checkmark.shield")
            }
            .buttonStyle(.geminiTonal)

            Spacer()
        }
    }

    private func modelColor(_ model: String, palette: GeminiPalette) -> Color {
        var key = model.lowercased()
        if key.hasPrefix("gemini-4-") { key = String(key.dropFirst("gemini-4-".count)) }
        else if key.hasPrefix("gemini-") { key = String(key.dropFirst("gemini-".count)) }
        switch key {
        case "auto": return palette.warning
        case "hydrogen": return palette.blue
        case "neon": return palette.purple
        case "carbon", "argon": return palette.positive
        default: return palette.blue
        }
    }

    static func localizedBucketLabel(_ raw: String, isChinese: Bool) -> String {
        let lower = raw.lowercased()
        if lower == "5h window" || lower.contains("5h") {
            return isChinese ? "5 小时窗口" : "5h Window"
        }
        if lower == "weekly" || lower.contains("week") {
            return isChinese ? "每周额度" : "Weekly"
        }
        if lower == "ai credits" || lower.contains("credit") {
            return isChinese ? "AI 积分" : "AI Credits"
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
