import GeminiWebCoreKit
import SwiftUI

struct OverviewView: View {
    @Bindable var store: AppStore
    let navigateTo: (SidebarDestination) -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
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
                                .foregroundStyle(.secondary)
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

                modelBreakdownCard
                quickActionsCard
            }
            .padding(20)
        }
    }

    private var kpiGrid: some View {
        let conc = store.queue?.concurrency ?? store.health?.concurrency
        let activeStr = conc.map { "\($0.active) / \($0.max)" } ?? "—"
        let queueSub = conc.map { c in
            let cap = c.maxQueue.map { "max \($0)" } ?? "unbounded"
            return "\(c.queued) queued · \(cap) · \(c.rejected) rejected"
        } ?? "Gateway unreachable"

        let stickyRate = store.stats.map { Formatters.percent($0.totals.stickyHitRate) } ?? "—"
        let stickySub = store.stats.map {
            "\($0.sticky.sessions) sessions · \($0.sticky.hits) hits / \($0.sticky.misses) misses"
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
            if let abuse = store.quota?.abuseStatus, !abuse.isEmpty { parts.append(abuse) }
            if let pct = primaryBucket?.usagePercentage {
                parts.append(String(format: "%.0f%% used", pct))
            }
            if !primaryIsAICredits, let aiCredits = store.quota?.aiCreditsRemaining {
                parts.append("AI \(Formatters.tokens(aiCredits))")
            }
            if let reset = primaryBucket?.resetAt, !reset.isEmpty { parts.append("Reset \(reset)") }
            return parts.isEmpty ? (store.quota?.error ?? "Quota summary") : parts.joined(separator: " · ")
        }()

        let uptimeText = store.stats.map { "Uptime \(Formatters.uptime($0.uptimeSeconds))" } ?? "Not connected"
        let isDegraded = store.isGatewayOnline && (store.health?.isDegraded == true)
        let gatewayValue = !store.isGatewayOnline ? "Offline" : (isDegraded ? "Degraded" : "Online")
        let gatewayTone: StatusTone = !store.isGatewayOnline ? .negative : (isDegraded ? .warning : .positive)
        let gatewaySubtitle: String = {
            if isDegraded, let reasons = store.health?.degradedReasons, !reasons.isEmpty {
                return reasons.joined(separator: " · ")
            }
            return store.health.map { "v\($0.version) · \(uptimeText)" } ?? uptimeText
        }()

        return LazyVGrid(columns: [GridItem(.adaptive(minimum: 180), spacing: 12)], spacing: 12) {
            MetricCard(
                title: "Gateway",
                value: gatewayValue,
                subtitle: gatewaySubtitle,
                symbol: isDegraded ? "exclamationmark.triangle" : "server.rack",
                tone: gatewayTone
            )
            MetricCard(
                title: "Concurrency & Queue",
                value: activeStr,
                subtitle: queueSub,
                symbol: "arrow.triangle.branch",
                tone: (conc?.queued ?? 0) > 0 ? .accent : .neutral
            )
            MetricCard(
                title: "Sticky Cache Hit Rate",
                value: stickyRate,
                subtitle: stickySub,
                symbol: "bolt.circle",
                tone: .accent
            )
            MetricCard(
                title: "Account Quota",
                value: quotaVal,
                subtitle: quotaSub,
                symbol: "chart.bar.doc.horizontal",
                tone: (store.quota?.ok ?? false) ? .positive : .warning
            )
        }
    }

    private var modelBreakdownCard: some View {
        SectionCard(
            title: "Per-Model Usage & Latency",
            subtitle: "In-memory telemetry since gateway startup (sanitized metadata only)",
            trailing: {
                if let totals = store.stats?.totals {
                    Text("\(totals.requestsTotal) total · avg \(Formatters.duration(ms: totals.avgLatencyMs))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
            }
        ) {
            if let byModel = store.stats?.byModel, !byModel.isEmpty {
                let maxReqs = max(1, byModel.values.map(\.requestsTotal).max() ?? 1)
                VStack(spacing: 12) {
                    ForEach(byModel.sorted(by: { $0.key < $1.key }), id: \.key) { model, counters in
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text(model.lowercased().hasPrefix("gemini-") ? model : "gemini-4-\(model)")
                                    .font(.callout.weight(.semibold))
                                StatusBadge(
                                    text: "\(counters.requestsOK) ok / \(counters.requestsFailed) err",
                                    tone: counters.requestsFailed == 0 ? .positive : .warning
                                )
                                Spacer()
                                Text("avg \(Formatters.duration(ms: counters.avgLatencyMs))")
                                    .font(.caption)
                                    .monospacedDigit()
                                    .foregroundStyle(.secondary)
                                Text("in \(Formatters.tokens(counters.inputTokensEst)) · out \(Formatters.tokens(counters.outputTokensEst)) · cached \(Formatters.tokens(counters.cachedTokensEst))")
                                    .font(.caption)
                                    .monospacedDigit()
                                    .foregroundStyle(.secondary)
                            }
                            GeometryReader { geo in
                                let fraction = CGFloat(counters.requestsTotal) / CGFloat(maxReqs)
                                ZStack(alignment: .leading) {
                                    RoundedRectangle(cornerRadius: 4)
                                        .fill(Color.primary.opacity(0.08))
                                    RoundedRectangle(cornerRadius: 4)
                                        .fill(modelColor(model).gradient)
                                        .frame(width: max(6, geo.size.width * fraction))
                                }
                            }
                            .frame(height: 8)
                        }
                    }
                }
            } else {
                Text("No completed requests recorded yet in this gateway session.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 8)
            }
        }
    }

    private var quickActionsCard: some View {
        SectionCard(title: "Quick Actions", subtitle: "Navigate or trigger common operations") {
            HStack(spacing: 10) {
                Button {
                    navigateTo(.queue)
                } label: {
                    Label("Manage Queue & Concurrency", systemImage: "slider.horizontal.3")
                }
                .buttonStyle(.borderedProminent)

                Button {
                    navigateTo(.modules)
                } label: {
                    Label("Manage Modules", systemImage: "square.stack.3d.up")
                }
                .buttonStyle(.bordered)

                Button {
                    navigateTo(.logs)
                } label: {
                    Label("Inspect Logs", systemImage: "doc.text.magnifyingglass")
                }
                .buttonStyle(.bordered)

                Spacer()

                Button {
                    Task { await store.refreshCookiesNow() }
                } label: {
                    Label("Refresh Cookies", systemImage: "key.radiowaves.forward")
                }
                .buttonStyle(.bordered)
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

    private func modelColor(_ model: String) -> Color {
        var key = model.lowercased()
        if key.hasPrefix("gemini-4-") {
            key = String(key.dropFirst("gemini-4-".count))
        }
        switch key {
        case "auto": return .orange
        case "hydrogen": return .teal
        case "neon": return .blue
        case "carbon": return .purple
        case "argon": return .indigo
        default: return .accentColor
        }
    }
}
