import AppKit
import GeminiWebCoreKit
import SwiftUI

struct OverviewView: View {
    @Bindable var store: AppStore
    let navigateTo: (SidebarDestination) -> Void
    @State private var copiedEndpoint: Bool = false
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let palette = GeminiPalette(scheme: colorScheme)
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                heroStrip(palette: palette)
                kpiGrid

                if let health = store.health, health.isDegraded {
                    let reasons = health.degradedReasons ?? []
                    SectionCard(
                        title: "Gateway Health Degraded",
                        subtitle: degradedHealthSubtitle(health),
                        trailing: {
                            StatusBadge(text: "Degraded", tone: .warning)
                        }
                    ) {
                        if reasons.isEmpty {
                            Text("Gateway reported status \"\(health.status)\".")
                                .font(.callout)
                                .foregroundStyle(palette.textSecondary)
                        } else {
                            VStack(alignment: .leading, spacing: 6) {
                                ForEach(reasons, id: \.self) { reason in
                                    StatusBadge(text: reason, tone: .warning)
                                }
                            }
                        }
                    }
                }

                if let cooldowns = store.stats?.processSessionCooldowns, !cooldowns.isEmpty {
                    SectionCard(title: "Active Model Cooldowns", subtitle: "Automatic retries temporarily paused after upstream errors") {
                        HStack(spacing: 10) {
                            ForEach(cooldowns.sorted(by: { $0.key < $1.key }), id: \.key) { model, secs in
                                StatusBadge(text: "\(model): \(secs)s", tone: .warning)
                            }
                        }
                    }
                }

                modelBreakdownCard(palette: palette)
                quickActionsCard
            }
            .padding(.horizontal, 24)
            .padding(.top, 6)
            .padding(.bottom, 28)
        }
    }

    private func heroStrip(palette: GeminiPalette) -> some View {
        let isDegraded = store.isGatewayOnline && (store.health?.isDegraded == true)
        return HStack(spacing: 16) {
            ZStack {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(palette.surfaceElevated)
                    .frame(width: 44, height: 44)
                GeminiSparkleView(size: 24)
            }

            VStack(alignment: .leading, spacing: 3) {
                Text(!store.isGatewayOnline ? "Local Gateway Offline" : (isDegraded ? "Local Gateway Degraded" : "Gemini Web Control Plane"))
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(palette.textPrimary)
                Text("Anthropic & OpenAI API · \(store.gatewayBaseURL)")
                    .font(.caption)
                    .foregroundStyle(palette.textSecondary)
                    .monospaced()
            }

            Spacer()

            Button {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(store.gatewayBaseURL, forType: .string)
                copiedEndpoint = true
                Task {
                    try? await Task.sleep(for: .seconds(1.8))
                    copiedEndpoint = false
                }
            } label: {
                Label(copiedEndpoint ? "Copied URL" : "Copy Base URL", systemImage: copiedEndpoint ? "checkmark" : "doc.on.doc")
            }
            .buttonStyle(.geminiTonal)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 16)
        .background(
            ZStack(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .fill(palette.surface)
                LinearGradient(
                    colors: [
                        palette.blue.opacity(colorScheme == .dark ? 0.08 : 0.06),
                        palette.purple.opacity(colorScheme == .dark ? 0.05 : 0.03),
                        Color.clear,
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
            }
        )
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(palette.border, lineWidth: 1)
        )
    }

    private var kpiGrid: some View {
        let conc = store.queue?.concurrency ?? store.health?.concurrency
        let activeStr = conc.map { "\($0.active) / \($0.max)" } ?? "—"
        let queueSub = conc.map { c in
            let cap = c.maxQueue.map { "max \($0)" } ?? "unbounded"
            return "\(c.queued) queued · \(cap)"
        } ?? "Gateway unreachable"

        let stickyRate = store.stats.map { Formatters.percent($0.totals.stickyHitRate) } ?? "—"
        let stickySub = store.stats.map {
            "\($0.sticky.sessions) sessions · \($0.sticky.hits)h / \($0.sticky.misses)m"
        } ?? "No stats yet"

        let primaryBucket = store.quota?.buckets.first
        let primaryIsAICredits: Bool = {
            if let primaryBucket {
                return primaryBucket.id == "ai_credits"
            }
            return store.quota?.aiCreditsRemaining != nil
        }()
        let quotaVal: String = {
            if let rem = primaryBucket?.remaining, let lim = primaryBucket?.limit {
                return "\(Formatters.tokens(rem)) / \(Formatters.tokens(lim))"
            }
            if let pct = primaryBucket?.usagePercentage {
                return String(format: "%.0f%% used", pct)
            }
            if let rem = primaryBucket?.remaining {
                return "\(Formatters.tokens(rem)) credits"
            }
            if let aiCredits = store.quota?.aiCreditsRemaining {
                return "\(Formatters.tokens(aiCredits)) credits"
            }
            if let ok = store.quota?.ok {
                return ok ? "Available" : "Unavailable"
            }
            return "—"
        }()
        let quotaSub: String = {
            if store.quota?.ok == false, let err = store.quota?.error, !err.isEmpty {
                return err
            }
            var parts: [String] = []
            if let tier = store.quota?.tier, !tier.isEmpty { parts.append(tier.uppercased()) }
            if let pct = primaryBucket?.usagePercentage {
                parts.append(String(format: "%.0f%% used", pct))
            }
            if !primaryIsAICredits, let aiCredits = store.quota?.aiCreditsRemaining {
                parts.append("AI \(Formatters.tokens(aiCredits))")
            }
            if let reset = primaryBucket?.resetAt, !reset.isEmpty {
                parts.append("Reset \(Formatters.shortReset(reset))")
            }
            return parts.isEmpty ? (store.quota?.error ?? "Quota summary") : parts.joined(separator: " · ")
        }()

        let uptimeText = store.stats.map { "Up \(Formatters.uptime($0.uptimeSeconds))" } ?? "Not connected"
        let isDegraded = store.isGatewayOnline && (store.health?.isDegraded == true)
        let gatewayValue = !store.isGatewayOnline ? "Offline" : (isDegraded ? "Degraded" : "Online")
        let gatewayTone: StatusTone = !store.isGatewayOnline ? .negative : (isDegraded ? .warning : .positive)
        let gatewaySubtitle: String = {
            if isDegraded, let reasons = store.health?.degradedReasons, !reasons.isEmpty {
                return reasons.joined(separator: " · ")
            }
            return store.health.map { "v\($0.version) · \(uptimeText)" } ?? uptimeText
        }()

        return LazyVGrid(columns: [GridItem(.adaptive(minimum: 185), spacing: 14)], spacing: 14) {
            MetricCard(
                title: "Gateway",
                value: gatewayValue,
                subtitle: gatewaySubtitle,
                symbol: isDegraded ? "exclamationmark.triangle" : "checkmark.circle",
                tone: gatewayTone
            )
            MetricCard(
                title: "Concurrency",
                value: activeStr,
                subtitle: queueSub,
                symbol: "arrow.triangle.branch",
                tone: (conc?.queued ?? 0) > 0 ? .accent : .neutral
            )
            MetricCard(
                title: "Sticky Cache",
                value: stickyRate,
                subtitle: stickySub,
                symbol: "bolt",
                tone: .accent
            )
            MetricCard(
                title: "Account Quota",
                value: quotaVal,
                subtitle: quotaSub,
                symbol: "sparkles",
                tone: (store.quota?.ok ?? false) ? .positive : .warning
            )
        }
    }

    private func modelBreakdownCard(palette: GeminiPalette) -> some View {
        SectionCard(
            title: "Per-Model Usage & Latency",
            subtitle: "In-memory session telemetry (zero prompt or cookie logging)",
            trailing: {
                if let totals = store.stats?.totals {
                    Text("\(totals.requestsTotal) req · avg \(Formatters.duration(ms: totals.avgLatencyMs))")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(palette.textSecondary)
                        .monospacedDigit()
                }
            }
        ) {
            if let byModel = store.stats?.byModel, !byModel.isEmpty {
                let maxReqs = max(1, byModel.values.map(\.requestsTotal).max() ?? 1)
                VStack(spacing: 14) {
                    ForEach(byModel.sorted(by: { $0.key < $1.key }), id: \.key) { model, counters in
                        VStack(alignment: .leading, spacing: 8) {
                            HStack(spacing: 10) {
                                Text(model.lowercased().hasPrefix("gemini-") ? model : "gemini-4-\(model)")
                                    .font(.callout.weight(.semibold))
                                    .foregroundStyle(palette.textPrimary)
                                StatusBadge(
                                    text: "\(counters.requestsOK) ok / \(counters.requestsFailed) err",
                                    tone: counters.requestsFailed == 0 ? .positive : .warning
                                )
                                Spacer()
                                Text("avg \(Formatters.duration(ms: counters.avgLatencyMs))")
                                    .font(.caption)
                                    .monospacedDigit()
                                    .foregroundStyle(palette.textSecondary)
                                Text("in \(Formatters.tokens(counters.inputTokensEst)) · out \(Formatters.tokens(counters.outputTokensEst)) · cached \(Formatters.tokens(counters.cachedTokensEst))")
                                    .font(.caption)
                                    .monospacedDigit()
                                    .foregroundStyle(palette.textTertiary)
                            }
                            GeometryReader { geo in
                                let fraction = CGFloat(counters.requestsTotal) / CGFloat(maxReqs)
                                ZStack(alignment: .leading) {
                                    Capsule()
                                        .fill(palette.surfaceHover)
                                    Capsule()
                                        .fill(modelColor(model, palette: palette))
                                        .frame(width: max(8, geo.size.width * fraction))
                                }
                            }
                            .frame(height: 6)
                        }
                    }
                }
            } else {
                Text("No completed requests recorded yet in this gateway session.")
                    .font(.callout)
                    .foregroundStyle(palette.textSecondary)
                    .padding(.vertical, 8)
            }
        }
    }

    private var quickActionsCard: some View {
        SectionCard(title: "Quick Actions", subtitle: "Jump to scheduler, modules, logs, or refresh browser session") {
            HStack(spacing: 10) {
                Button {
                    navigateTo(.queue)
                } label: {
                    Label("Queue & Concurrency", systemImage: "slider.horizontal.3")
                }
                .buttonStyle(.geminiPrimary)

                Button {
                    navigateTo(.modules)
                } label: {
                    Label("Modules", systemImage: "shippingbox")
                }
                .buttonStyle(.geminiTonal)

                Button {
                    navigateTo(.logs)
                } label: {
                    Label("Inspect Logs", systemImage: "text.alignleft")
                }
                .buttonStyle(.geminiTonal)

                Spacer()

                Button {
                    Task { await store.refreshCookiesNow() }
                } label: {
                    Label("Refresh Cookies", systemImage: "key.radiowaves.forward")
                }
                .buttonStyle(.geminiTonal)
                .disabled(store.isRefreshingCookies)
            }
        }
    }

    private func degradedHealthSubtitle(_ health: GatewayHealth) -> String {
        var parts = ["Status: \(health.status)"]
        if let oldestRun = health.oldestRunningMs, oldestRun > 0 {
            parts.append("oldest running \(Formatters.duration(ms: oldestRun))")
        }
        if let oldestQueue = health.oldestQueuedMs, oldestQueue > 0 {
            parts.append("oldest queued \(Formatters.duration(ms: oldestQueue))")
        }
        return parts.joined(separator: " · ")
    }

    private func modelColor(_ model: String, palette: GeminiPalette) -> Color {
        var key = model.lowercased()
        if key.hasPrefix("gemini-4-") {
            key = String(key.dropFirst("gemini-4-".count))
        }
        switch key {
        case "auto": return palette.warning
        case "hydrogen": return palette.positive
        case "neon": return palette.blue
        case "carbon": return palette.purple
        case "argon": return palette.purple
        default: return palette.blue
        }
    }
}
