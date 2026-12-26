import GeminiWebCoreKit
import SwiftUI

extension OverviewView {
    func quotaBucketsStrip(buckets: [QuotaBucket], palette: GeminiPalette) -> some View {
        let shown = Array(buckets.prefix(4))
        return HStack(spacing: 0) {
            ForEach(Array(shown.enumerated()), id: \.element.id) { idx, bucket in
                if idx > 0 {
                    Rectangle()
                        .fill(palette.dividerSubtle)
                        .frame(width: 0.5)
                        .padding(.vertical, 10)
                }
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        Text(Self.localizedBucketLabel(bucket.label, lang: lang))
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
                        let remPct: Double? = {
                            if let pct = bucket.usagePercentage { return max(0, min(100, 100.0 - pct)) }
                            if let rem = bucket.remaining, let lim = bucket.limit, lim > 0 { return max(0, min(100, Double(rem) / Double(lim) * 100.0)) }
                            return nil
                        }()
                        if let remPct {
                            Text(lang.text(zh: "剩余 \(Int(remPct.rounded()))%", en: "\(Int(remPct.rounded()))% left"))
                                .font(.system(size: 13.5, weight: .semibold))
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
                            Text(lang.text(zh: "重置 \(Formatters.shortReset(reset))", en: "Reset \(Formatters.shortReset(reset))"))
                                .font(.system(size: 11))
                                .foregroundStyle(palette.textTertiary)
                        }
                    }
                    if let pct = bucket.usagePercentage {
                        let fraction = max(0, min(1, 1.0 - (pct / 100.0)))
                        GeometryReader { geo in
                            ZStack(alignment: .leading) {
                                Capsule().fill(palette.dividerSubtle)
                                Capsule()
                                    .fill(pct > 85 ? palette.warning : palette.blue)
                                    .frame(width: geo.size.width * fraction)
                            }
                        }
                        .frame(height: 3)
                        Text(lang.text(zh: String(format: "已用 %.0f%%", pct), en: String(format: "%.0f%% used", pct)))
                            .font(.system(size: 10.5))
                            .foregroundStyle(palette.textTertiary)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 11)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(palette.surface)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(palette.glassStroke, lineWidth: 0.5)
        )
    }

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
                        StatusBadge(
                            text: lang.text(
                                zh: "\(totals.requestsTotal) 次请求 · 均值 \(Formatters.duration(ms: totals.avgLatencyMs))",
                                en: "\(totals.requestsTotal) req · avg \(Formatters.duration(ms: totals.avgLatencyMs))"
                            ),
                            tone: .neutral
                        )
                    }
                    Button(lang.text(zh: "查看请求记录 ›", en: "View Requests ›")) {
                        openActivityTab?(.requests)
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
                            GeometryReader { geo in
                                let fraction = CGFloat(counters.requestsTotal) / CGFloat(maxReqs)
                                ZStack(alignment: .leading) {
                                    Capsule()
                                        .fill(palette.dividerSubtle)
                                    Capsule()
                                        .fill(modelColor(model, palette: palette))
                                        .frame(width: max(10, geo.size.width * fraction))
                                }
                            }
                            .frame(height: 3.5)
                        }
                        .padding(.vertical, 11)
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

    func modelColor(_ model: String, palette: GeminiPalette) -> Color {
        var key = model.lowercased()
        if key.hasPrefix("gemini-4-") { key = String(key.dropFirst("gemini-4-".count)) }
        else if key.hasPrefix("gemini-") { key = String(key.dropFirst("gemini-".count)) }
        switch key {
        case "auto": return palette.warning
        case "helium", "hydrogen": return palette.blue
        case "neon": return palette.purple
        case "carbon", "argon": return palette.positive
        default: return palette.blue
        }
    }
}
