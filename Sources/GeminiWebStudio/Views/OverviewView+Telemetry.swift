import GeminiWebCoreKit
import SwiftUI

extension OverviewView {
    func modelBreakdownCard(palette: GeminiPalette) -> some View {
        SectionCard(
            title: lang.text(zh: "模型遥测与延迟", en: "Model Telemetry & Latency"),
            subtitle: lang.text(
                zh: "仅在内存中统计会话指标，不记录提示词或 Cookie",
                en: "In-memory session counters with zero prompt or cookie logging"
            ),
            trailing: {
                HStack(spacing: 8) {
                    if let totals = store.stats?.totals {
                        let retryTotal = (totals.toolAmnesiaRetries ?? 0) + (totals.cannedRefusalRetries ?? 0)
                        if retryTotal > 0 {
                            StatusBadge(
                                text: lang.text(zh: "自愈重试 \(retryTotal) 次", en: "\(retryTotal) retries"),
                                tone: .warning
                            )
                        }
                        StatusBadge(
                            text: lang.text(
                                zh: "\(totals.requestsTotal) 次请求 · 均值 \(Formatters.duration(ms: totals.avgLatencyMs))",
                                en: "\(totals.requestsTotal) req · avg \(Formatters.duration(ms: totals.avgLatencyMs))"
                            ),
                            tone: .neutral
                        )
                    }
                    Button(lang.text(zh: "查看请求记录 ›", en: "View Requests ›")) {
                        openGatewayTab?(.requests)
                    }
                    .buttonStyle(.geminiGhost)
                }
            }
        ) {
            if let byModel = store.stats?.byModel, !byModel.isEmpty {
                let maxReqs = max(1, byModel.values.map(\.requestsTotal).max() ?? 1)
                let sorted = byModel.sorted(by: { $0.key < $1.key })
                VStack(spacing: 0) {
                    ForEach(Array(sorted.enumerated()), id: \.element.key) { idx, entry in
                        let model = entry.key
                        let counters = entry.value
                        if idx > 0 {
                            Rectangle()
                                .fill(palette.dividerSubtle)
                                .frame(height: 0.5)
                        }
                        VStack(alignment: .leading, spacing: 6) {
                            HStack(spacing: 10) {
                                Circle()
                                    .fill(modelColor(model, palette: palette))
                                    .frame(width: 7, height: 7)
                                Text(model.lowercased().hasPrefix("gemini-") ? model : "gemini-4-\(model)")
                                    .font(.system(size: 13.5, weight: .medium))
                                    .foregroundStyle(palette.textPrimary)
                                InlineStatusDot(
                                    text: lang.text(
                                        zh: "成功 \(counters.requestsOK) · 失败 \(counters.requestsFailed)",
                                        en: "\(counters.requestsOK) ok · \(counters.requestsFailed) err"
                                    ),
                                    tone: counters.requestsFailed == 0 ? .positive : .warning
                                )
                                let amnesia = counters.toolAmnesiaRetries ?? 0
                                let refusal = counters.cannedRefusalRetries ?? 0
                                if amnesia > 0 || refusal > 0 {
                                    Text(retryBreakdownText(amnesia: amnesia, refusal: refusal))
                                        .font(.system(size: 11, weight: .medium))
                                        .monospacedDigit()
                                        .foregroundStyle(palette.warning)
                                }
                                Spacer()
                                if let ttft = counters.avgTtftMs, ttft > 0 {
                                    Text("TTFT \(Formatters.duration(ms: ttft))")
                                        .font(.system(size: 11.5, weight: .medium))
                                        .monospacedDigit()
                                        .foregroundStyle(palette.blue)
                                }
                                Text(
                                    lang.text(
                                        zh: "均值 \(Formatters.duration(ms: counters.avgLatencyMs))",
                                        en: "avg \(Formatters.duration(ms: counters.avgLatencyMs))"
                                    )
                                )
                                .font(.system(size: 12))
                                .monospacedDigit()
                                .foregroundStyle(palette.textSecondary)
                                Text(
                                    lang.text(
                                        zh: "输入 \(Formatters.tokens(counters.inputTokensEst)) · 输出 \(Formatters.tokens(counters.outputTokensEst)) · 缓存 \(Formatters.tokens(counters.cachedTokensEst))",
                                        en: "in \(Formatters.tokens(counters.inputTokensEst)) · out \(Formatters.tokens(counters.outputTokensEst)) · cached \(Formatters.tokens(counters.cachedTokensEst))"
                                    )
                                )
                                .font(.system(size: 11.5))
                                .monospacedDigit()
                                .foregroundStyle(palette.textTertiary)
                            }
                            let fraction = Double(counters.requestsTotal) / Double(maxReqs)
                            ProportionalBar(
                                fraction: fraction,
                                fill: modelColor(model, palette: palette),
                                height: 4
                            )
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 11)
                        .background(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(palette.surfaceHover.opacity(0.45))
                        )
                        .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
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

    func servicesSummaryRow(palette: GeminiPalette) -> some View {
        let gatewayTotal = store.stats.map { "\($0.totals.requestsTotal)" } ?? "—"
        let mcpTotal = store.mcpMonitor.map { "\($0.operationsSummary.total)" } ?? "—"
        let mcpFailed = store.mcpMonitor?.operationsSummary.failed ?? 0
        let approverEnabled = store.runtimeConfig?.webTaskApprovalsEnabled
            ?? store.health?.webTaskApprovalsEnabled
            ?? false

        return HStack(spacing: 12) {
            ServiceSummaryCard(
                title: lang.text(zh: "API 网关", en: "API Gateway"),
                value: gatewayTotal,
                subtitle: store.isGatewayOnline
                    ? lang.text(zh: "运行中 · 累计请求", en: "Running · Requests")
                    : lang.text(zh: "已离线", en: "Offline"),
                symbol: "waveform.path.ecg",
                tone: store.isGatewayOnline ? .positive : .negative
            ) {
                navigateTo(.gateway)
            }

            ServiceSummaryCard(
                title: "MCP",
                value: mcpTotal,
                subtitle: mcpFailed > 0
                    ? lang.text(zh: "失败 \(mcpFailed) 项", en: "\(mcpFailed) failed")
                    : lang.text(zh: "操作记录", en: "Operations"),
                symbol: "puzzlepiece.extension",
                tone: mcpFailed > 0 ? .warning : .accent
            ) {
                navigateTo(.mcp)
            }

            ServiceSummaryCard(
                title: lang.text(zh: "自动批准", en: "Auto-Approver"),
                value: approverEnabled
                    ? lang.text(zh: "已启用", en: "Enabled")
                    : lang.text(zh: "未启用", en: "Off"),
                subtitle: lang.text(zh: "Web 任务自动批准", en: "Web task approval"),
                symbol: "checkmark.shield",
                tone: approverEnabled ? .positive : .neutral
            ) {
                navigateTo(.approver)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private func retryBreakdownText(amnesia: Int, refusal: Int) -> String {
        if amnesia > 0 && refusal > 0 {
            return lang.text(zh: "工具遗忘 \(amnesia) · 拒答 \(refusal)", en: "amnesia \(amnesia) · refusal \(refusal)")
        }
        if amnesia > 0 {
            return lang.text(zh: "工具遗忘 \(amnesia)", en: "amnesia \(amnesia)")
        }
        return lang.text(zh: "拒答重试 \(refusal)", en: "refusal \(refusal)")
    }

    func modelColor(_ model: String, palette: GeminiPalette) -> Color {
        var key = model.lowercased()
        if key.hasPrefix("gemini-4-") { key = String(key.dropFirst("gemini-4-".count)) }
        else if key.hasPrefix("gemini-") { key = String(key.dropFirst("gemini-".count)) }
        switch key {
        case "auto": return palette.blue
        case "helium", "hydrogen": return palette.teal
        case "neon": return palette.indigo
        case "carbon", "argon": return palette.textSecondary
        default: return palette.blue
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
        case "rate_limited":
            return lang.text(zh: "上游临时限流（冷却中）", en: "Upstream Rate Limited (Cooldown)")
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

    func degradedHealthSubtitle(_ health: GatewayHealth) -> String {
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

private struct ServiceSummaryCard: View {
    let title: String
    let value: String
    let subtitle: String
    let symbol: String
    let tone: StatusTone
    let action: () -> Void

    @State private var isHovered = false
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let palette = GeminiPalette(scheme: colorScheme)
        let accent = tone.color(in: palette)

        Button(action: action) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .fill(palette.tintFill(for: tone))
                            .frame(width: 26, height: 26)
                        Image(systemName: symbol)
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(tone == .neutral ? palette.textSecondary : accent)
                    }
                    Text(title)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(palette.textPrimary)
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(palette.textTertiary)
                }
                Text(value)
                    .font(.system(size: 20, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(palette.textPrimary)
                    .lineLimit(1)
                Text(subtitle)
                    .font(.system(size: 11.5))
                    .foregroundStyle(palette.textTertiary)
                    .lineLimit(1)
            }
            .padding(14)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(isHovered ? palette.surfaceElevated : palette.surface)
                    .shadow(
                        color: palette.cardShadowColor,
                        radius: 6,
                        x: 0,
                        y: 2
                    )
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(palette.cardBorderGradient, lineWidth: 0.75)
            )
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            withAnimation(.easeInOut(duration: 0.14)) {
                isHovered = hovering
            }
        }
    }
}
