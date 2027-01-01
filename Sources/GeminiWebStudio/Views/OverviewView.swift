import AppKit
import GeminiWebCoreKit
import SwiftUI

struct OverviewView: View {
    @Bindable var store: AppStore
    let navigateTo: (SidebarDestination) -> Void
    var openGatewayTab: ((GatewayTab) -> Void)? = nil
    @State private var copiedEndpoint: Bool = false
    @State private var copyEndpointTask: Task<Void, Never>? = nil
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.studioLang) var lang

    var body: some View {
        let palette = GeminiPalette(scheme: colorScheme)
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                compactStatusStrip(palette: palette)
                gatewayAttentionBanner(palette: palette)
                gatewayGuardBanner(palette: palette)
                permissionSetupBanner(palette: palette)
                balancedOverviewRow(palette: palette)

                if let health = store.health, health.isDegraded {
                    let reasons = health.degradedReasons ?? []
                    SectionCard(
                        title: lang.text(zh: "网关健康告警", en: "Gateway Health Attention"),
                        subtitle: degradedHealthSubtitle(health),
                        trailing: {
                            InlineStatusDot(text: lang.text(zh: "需关注", en: "Degraded"), tone: .warning)
                        }
                    ) {
                        if reasons.isEmpty {
                            Text(lang.text(zh: "网关当前返回状态「\(health.status)」。", en: "Gateway reported status \"\(health.status)\"."))
                                .font(.system(size: 13.5))
                                .foregroundStyle(palette.textSecondary)
                        } else {
                            HStack(spacing: 12) {
                                ForEach(reasons, id: \.self) { reason in
                                    InlineStatusDot(text: Self.localizedDegradedReason(reason, lang: lang), tone: .warning)
                                }
                            }
                        }
                    }
                }

                if let cooldowns = store.stats?.processSessionCooldowns, !cooldowns.isEmpty {
                    SectionCard(
                        title: lang.text(zh: "模型冷却中", en: "Active Model Cooldowns")
                    ) {
                        HStack(spacing: 12) {
                            ForEach(cooldowns.sorted(by: { $0.key < $1.key }), id: \.key) { model, secs in
                                InlineStatusDot(
                                    text: lang.text(zh: "\(model): \(secs) 秒", en: "\(model): \(secs)s"),
                                    tone: .warning
                                )
                            }
                        }
                    }
                }

                modelBreakdownCard(palette: palette)
                servicesSummaryRow(palette: palette)
            }
            .frame(maxWidth: 960, alignment: .leading)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 28)
            .padding(.top, 16)
            .padding(.bottom, 28)
        }
        .onDisappear {
            copyEndpointTask?.cancel()
            copyEndpointTask = nil
        }
    }

    private func compactStatusStrip(palette: GeminiPalette) -> some View {
        let isDegraded = store.isGatewayOnline && (store.health?.isDegraded == true)
        let dotTone: StatusTone = !store.isGatewayOnline ? .negative : (isDegraded ? .warning : .positive)
        let uptimeText = store.stats.map { Formatters.uptime($0.uptimeSeconds) }
        let statusSummary: String = {
            if !store.isGatewayOnline {
                return lang.text(zh: "本地网关已离线", en: "Local gateway offline")
            }
            var parts: [String] = [lang.text(zh: "本地网关运行中", en: "Local gateway running")]
            if let v = store.health?.version { parts.append("v\(v)") }
            if let up = uptimeText { parts.append(lang.text(zh: "运行 \(up)", en: "up \(up)")) }
            return parts.joined(separator: " · ")
        }()

        return HStack(spacing: 12) {
            InlineStatusDot(text: statusSummary, tone: dotTone)

            HStack(spacing: 6) {
                Text(store.gatewayBaseURL)
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundStyle(palette.textTertiary)
                    .lineLimit(1)
                    .textSelection(.enabled)
                Button {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(store.gatewayBaseURL, forType: .string)
                    copiedEndpoint = true
                    copyEndpointTask?.cancel()
                    copyEndpointTask = Task {
                        try? await Task.sleep(for: .seconds(1.8))
                        guard !Task.isCancelled else { return }
                        copiedEndpoint = false
                    }
                } label: {
                    Image(systemName: copiedEndpoint ? "checkmark" : "doc.on.doc")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(copiedEndpoint ? palette.positive : palette.textTertiary)
                }
                .buttonStyle(.plain)
                .help(copiedEndpoint ? lang.text(zh: "已复制", en: "Copied") : lang.text(zh: "复制地址", en: "Copy URL"))
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 4)
            .background(palette.surfaceElevated, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .strokeBorder(palette.glassStroke, lineWidth: 0.6)
            )

            Spacer()

            if let tier = store.quota?.tier, !tier.isEmpty {
                Text(tier.uppercased())
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(palette.textTertiary)
            }

            Button {
                navigateTo(.connect)
            } label: {
                Text(lang.text(zh: "接入应用", en: "Connect Apps"))
            }
            .buttonStyle(.geminiPrimaryCompact)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 11)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(palette.surface)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(palette.cardBorderGradient, lineWidth: 0.75)
        )
    }

    private func balancedOverviewRow(palette: GeminiPalette) -> some View {
        let buckets = Array((store.quota?.buckets ?? []).prefix(2))
        let conc = store.queue?.concurrency ?? store.health?.concurrency
        let activeStr = conc.map { "\($0.active)/\($0.max)" } ?? "—"
        let concSub: String? = conc.flatMap { c in
            c.queued > 0 ? lang.text(zh: "排队中 \(c.queued)", en: "Queued \(c.queued)") : nil
        }
        let totals = store.stats?.totals
        let hitRate = totals.map { Formatters.percent($0.stickyHitRate) } ?? "—"
        let hitSub: String? = totals.flatMap { t in
            (t.stickyHits + t.stickyMisses) > 0
                ? lang.text(zh: "命中 \(t.stickyHits) · 未命中 \(t.stickyMisses)", en: "\(t.stickyHits) hits · \(t.stickyMisses) misses")
                : nil
        }
        let totalReqs = totals.map { "\($0.requestsTotal)" } ?? "—"
        let totalRetries = (totals?.toolAmnesiaRetries ?? 0) + (totals?.cannedRefusalRetries ?? 0)
        let reqSub: String? = {
            if totalRetries > 0 {
                return lang.text(zh: "自愈重试 \(totalRetries) 次", en: "\(totalRetries) retries")
            }
            if let sessions = store.stats?.sticky.sessions, sessions > 0 {
                return lang.text(zh: "\(sessions) 个活跃会话", en: "\(sessions) active sessions")
            }
            return nil
        }()
        let avgLat = totals.map { Formatters.duration(ms: $0.avgLatencyMs) } ?? "—"
        let ttftSub: String? = totals?.avgTtftMs.flatMap { ms in
            ms > 0 ? "TTFT \(Formatters.duration(ms: ms))" : nil
        }
        let reserveProtected = store.health?.quotaReserve?.protected == true

        return HStack(alignment: .top, spacing: 14) {
            SectionCard(
                title: lang.text(zh: "账号配额", en: "Account Quota"),
                fillHeight: true,
                trailing: {
                    if reserveProtected {
                        StatusBadge(text: lang.text(zh: "配额保护中", en: "Reserve Guard"), tone: .warning)
                    }
                }
            ) {
                if buckets.isEmpty {
                    Text(store.quota?.error ?? lang.text(zh: "暂无配额数据", en: "No quota data"))
                        .font(.system(size: 12.5))
                        .foregroundStyle(palette.textTertiary)
                } else {
                    VStack(spacing: 12) {
                        ForEach(buckets) { bucket in
                            let remPct: Double? = {
                                if let pct = bucket.usagePercentage { return max(0, min(100, 100.0 - pct)) }
                                if let rem = bucket.remaining, let lim = bucket.limit, lim > 0 {
                                    return max(0, min(100, Double(rem) / Double(lim) * 100.0))
                                }
                                return nil
                            }()
                            VStack(alignment: .leading, spacing: 5) {
                                HStack {
                                    Text(Self.localizedBucketLabel(bucket.label, lang: lang))
                                        .font(.system(size: 12.5, weight: .medium))
                                        .foregroundStyle(palette.textSecondary)
                                    Spacer()
                                    if let remPct {
                                        Text(lang.text(zh: "剩余 \(Int(remPct.rounded()))%", en: "\(Int(remPct.rounded()))% left"))
                                            .font(.system(size: 13, weight: .semibold))
                                            .monospacedDigit()
                                            .foregroundStyle(palette.textPrimary)
                                    }
                                    if let reset = bucket.resetAt, !reset.isEmpty {
                                        Text(lang.text(zh: "重置 \(Formatters.shortReset(reset))", en: "Reset \(Formatters.shortReset(reset))"))
                                            .font(.system(size: 11.5))
                                            .foregroundStyle(palette.textTertiary)
                                    }
                                }
                                if let remPct {
                                    ProportionalBar(
                                        fraction: remPct / 100.0,
                                        fill: remPct < 15 ? palette.warning : palette.blue,
                                        height: 5
                                    )
                                }
                            }
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            SectionCard(
                title: lang.text(zh: "实时负载", en: "Live Load"),
                fillHeight: true,
                trailing: {
                    Button {
                        openGatewayTab?(.queue)
                    } label: {
                        Text(lang.text(zh: "队列 ›", en: "Queue ›"))
                            .font(.system(size: 12))
                    }
                    .buttonStyle(.geminiGhost)
                }
            ) {
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                    loadMetricCell(
                        label: lang.text(zh: "并发", en: "Concurrency"),
                        value: activeStr,
                        sub: concSub,
                        subColor: concSub != nil ? palette.warning : nil,
                        palette: palette
                    )
                    loadMetricCell(
                        label: lang.text(zh: "缓存命中", en: "Cache Hit"),
                        value: hitRate,
                        sub: hitSub,
                        palette: palette
                    )
                    loadMetricCell(
                        label: lang.text(zh: "总请求", en: "Total Req"),
                        value: totalReqs,
                        sub: reqSub,
                        subColor: totalRetries > 0 ? palette.warning : nil,
                        palette: palette
                    )
                    loadMetricCell(
                        label: lang.text(zh: "均耗时", en: "Avg Latency"),
                        value: avgLat,
                        sub: ttftSub,
                        subColor: ttftSub != nil ? palette.blue : nil,
                        palette: palette
                    )
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private func loadMetricCell(
        label: String,
        value: String,
        sub: String? = nil,
        subColor: Color? = nil,
        palette: GeminiPalette
    ) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label)
                .font(.system(size: 11.5))
                .foregroundStyle(palette.textTertiary)
            Text(value)
                .font(.system(size: 17, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(palette.textPrimary)
            if let sub, !sub.isEmpty {
                Text(sub)
                    .font(.system(size: 10.5))
                    .monospacedDigit()
                    .foregroundStyle(subColor ?? palette.textTertiary)
                    .lineLimit(1)
            }
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 9)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(palette.surfaceElevated, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(palette.glassStroke, lineWidth: 0.6)
        )
    }
}
