import AppKit
import GeminiWebCoreKit
import SwiftUI

struct OverviewView: View {
    @Bindable var store: AppStore
    let navigateTo: (SidebarDestination) -> Void
    var openActivityTab: ((ActivityTab) -> Void)? = nil
    @State private var copiedEndpoint: Bool = false
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.studioLang) var lang

    var body: some View {
        let palette = GeminiPalette(scheme: colorScheme)
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                compactStatusStrip(palette: palette)
                gatewayAttentionBanner(palette: palette)
                permissionSetupBanner(palette: palette)
                balancedOverviewRow(palette: palette)
                productLinesStrip(palette: palette)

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
            }
            .frame(maxWidth: 860, alignment: .leading)
            .padding(.horizontal, 28)
            .padding(.top, 8)
            .padding(.bottom, 24)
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
                    Task {
                        try? await Task.sleep(for: .seconds(1.8))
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
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(palette.surface)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(palette.glassStroke, lineWidth: 0.5)
        )
    }

    private func balancedOverviewRow(palette: GeminiPalette) -> some View {
        let buckets = Array((store.quota?.buckets ?? []).prefix(2))
        let conc = store.queue?.concurrency ?? store.health?.concurrency
        let activeStr = conc.map { "\($0.active)/\($0.max)" } ?? "—"
        let hitRate = store.stats.map { Formatters.percent($0.totals.stickyHitRate) } ?? "—"
        let totalReqs = store.stats.map { "\($0.totals.requestsTotal)" } ?? "—"
        let avgLat = store.stats.map { Formatters.duration(ms: $0.totals.avgLatencyMs) } ?? "—"

        return HStack(alignment: .top, spacing: 14) {
            SectionCard(title: lang.text(zh: "账号配额", en: "Account Quota")) {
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
                                    GeometryReader { geo in
                                        ZStack(alignment: .leading) {
                                            Capsule().fill(palette.surfaceChip)
                                            Capsule()
                                                .fill(remPct < 15 ? palette.warning : palette.blue)
                                                .frame(width: geo.size.width * max(0.03, remPct / 100.0))
                                        }
                                    }
                                    .frame(height: 3)
                                }
                            }
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity)

            SectionCard(
                title: lang.text(zh: "实时负载", en: "Live Load"),
                trailing: {
                    Button {
                        openActivityTab?(.queue)
                    } label: {
                        Text(lang.text(zh: "活动 ›", en: "Activity ›"))
                            .font(.system(size: 12))
                    }
                    .buttonStyle(.geminiGhost)
                }
            ) {
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                    loadMetricCell(label: lang.text(zh: "并发", en: "Concurrency"), value: activeStr, palette: palette)
                    loadMetricCell(label: lang.text(zh: "缓存命中", en: "Cache Hit"), value: hitRate, palette: palette)
                    loadMetricCell(label: lang.text(zh: "总请求", en: "Total Req"), value: totalReqs, palette: palette)
                    loadMetricCell(label: lang.text(zh: "均耗时", en: "Avg Latency"), value: avgLat, palette: palette)
                }
            }
            .frame(maxWidth: .infinity)
        }
    }

    private func loadMetricCell(label: String, value: String, palette: GeminiPalette) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(.system(size: 11.5))
                .foregroundStyle(palette.textTertiary)
            Text(value)
                .font(.system(size: 16, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(palette.textPrimary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func productLinesStrip(palette: GeminiPalette) -> some View {
        let conc = store.queue?.concurrency ?? store.health?.concurrency
        let apiStatus = store.isGatewayOnline
            ? lang.text(zh: "在线", en: "Online")
            : lang.text(zh: "离线", en: "Offline")
        let apiSub = conc.map { "\($0.active)/\($0.max)" } ?? "—"

        let mcpSummary = store.mcpMonitor?.operationsSummary
        let mcpTotal = mcpSummary?.total ?? 0
        let mcpActiveOrFailed = (mcpSummary?.running ?? 0) + (mcpSummary?.partial ?? 0) + (mcpSummary?.failed ?? 0)
        let mcpStatus = mcpActiveOrFailed > 0
            ? lang.text(zh: "\(mcpActiveOrFailed) 异常/进行中", en: "\(mcpActiveOrFailed) active/err")
            : lang.text(zh: "就绪", en: "Ready")

        let approverEnabled = store.runtimeConfig?.webTaskApprovalsEnabled
            ?? store.health?.webTaskApprovalsEnabled
            ?? false
        let approverStatus = approverEnabled
            ? lang.text(zh: "运行中", en: "Active")
            : lang.text(zh: "已暂停", en: "Paused")

        return HStack(spacing: 12) {
            productLineTile(
                title: lang.text(zh: "API 网关", en: "API Gateway"),
                status: apiStatus,
                detail: apiSub,
                tone: store.isGatewayOnline ? .positive : .neutral,
                palette: palette
            ) { navigateTo(.connect) }

            productLineTile(
                title: lang.text(zh: "MCP 服务", en: "MCP Server"),
                status: mcpStatus,
                detail: "\(mcpTotal)",
                tone: mcpActiveOrFailed > 0 ? .warning : .accent,
                palette: palette
            ) { openActivityTab?(.mcp) }

            productLineTile(
                title: lang.text(zh: "自动批准器", en: "Auto-Approver"),
                status: approverStatus,
                detail: approverEnabled ? "ON" : "OFF",
                tone: approverEnabled ? .positive : .neutral,
                palette: palette
            ) { navigateTo(.settings) }
        }
    }

    private func productLineTile(
        title: String,
        status: String,
        detail: String,
        tone: StatusTone,
        palette: GeminiPalette,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(title)
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(palette.textPrimary)
                    Spacer()
                    InlineStatusDot(text: status, tone: tone)
                }
                Text(detail)
                    .font(.system(size: 14, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(palette.textSecondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(12)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(palette.surface)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(palette.glassStroke, lineWidth: 0.5)
            )
        }
        .buttonStyle(.plain)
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
