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
            VStack(alignment: .leading, spacing: 24) {
                heroSection(palette: palette)
                kpiGrid

                if let buckets = store.quota?.buckets, buckets.count > 1 {
                    quotaBucketsStrip(buckets: buckets, palette: palette)
                }

                if let health = store.health, health.isDegraded {
                    let reasons = health.degradedReasons ?? []
                    SectionCard(
                        title: "Gateway Health Attention",
                        subtitle: degradedHealthSubtitle(health),
                        trailing: {
                            StatusBadge(text: "Degraded", tone: .warning)
                        }
                    ) {
                        if reasons.isEmpty {
                            Text("Gateway reported status \"\(health.status)\".")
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
                        title: "Active Model Cooldowns",
                        subtitle: "Automatic retries briefly paused after upstream rate limits"
                    ) {
                        HStack(spacing: 8) {
                            ForEach(cooldowns.sorted(by: { $0.key < $1.key }), id: \.key) { model, secs in
                                StatusBadge(text: "\(model): \(secs)s", tone: .warning)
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
            if !store.isGatewayOnline { return "Local Gateway Offline" }
            if isDegraded { return "Gateway Needs Attention" }
            return "Gemini Web Studio"
        }()

        return VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 6) {
                Text(greetingTitle)
                    .font(.system(size: 32, weight: .light))
                    .foregroundStyle(palette.textPrimary)
                Text("Anthropic & OpenAI local gateway with real-time queue control, module orchestration, and one-click hot updates.")
                    .font(.system(size: 14.5, weight: .regular))
                    .foregroundStyle(palette.textSecondary)
            }

            // Signature Floating 32px Gemini Pill (zero border, level-2 shadow over aurora halo)
            GeminiHeroPill {
                HStack(spacing: 14) {
                    GeminiSparkleView(size: 22)

                    VStack(alignment: .leading, spacing: 2) {
                        Text("Control Plane & API Endpoint")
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
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(store.gatewayBaseURL, forType: .string)
                        copiedEndpoint = true
                        Task {
                            try? await Task.sleep(for: .seconds(1.8))
                            copiedEndpoint = false
                        }
                    } label: {
                        Label(copiedEndpoint ? "Copied" : "Copy URL", systemImage: copiedEndpoint ? "checkmark" : "doc.on.doc")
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
            HStack(spacing: 14) {
                Image(systemName: "shield.lefthalf.filled.badge.checkmark")
                    .font(.system(size: 22))
                    .foregroundStyle(palette.blue)

                VStack(alignment: .leading, spacing: 4) {
                    Text("完成 macOS 权限批准，永久固定原生自动批准（无需 cua-driver）")
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(palette.textPrimary)
                    HStack(spacing: 8) {
                        StatusBadge(
                            text: axOK ? "辅助功能 ✓" : "辅助功能 待批准",
                            tone: axOK ? .positive : .warning
                        )
                        StatusBadge(
                            text: fdaOK ? "完全磁盘访问 ✓" : "完全磁盘访问 待批准",
                            tone: fdaOK ? .positive : .neutral
                        )
                    }
                }

                Spacer()

                Button {
                    let initialKind: PermissionGuideKind = axOK ? .fullDiskAccess : .accessibility
                    PermissionGuideWindowController.shared.present(kind: initialKind, store: store)
                } label: {
                    Label("开始权限向导", systemImage: "hand.draw")
                }
                .buttonStyle(.geminiPrimaryCompact)
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 14)
            .background(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .fill(palette.surface)
                    .shadow(color: palette.cardShadowColor, radius: 12, x: 0, y: 3)
            )
        }
    }

    private var kpiGrid: some View {
        let conc = store.queue?.concurrency ?? store.health?.concurrency
        let activeStr = conc.map { "\($0.active) / \($0.max)" } ?? "—"
        let concProgress: Double? = conc.map { $0.max > 0 ? Double($0.active) / Double($0.max) : 0 }
        let queueSub = conc.map { c in
            let cap = c.maxQueue.map { "max \($0)" } ?? "unbounded"
            return "\(c.queued) queued · \(cap)"
        } ?? "Gateway unreachable"

        let stickyRate = store.stats.map { Formatters.percent($0.totals.stickyHitRate) } ?? "—"
        let stickyProgress = store.stats?.totals.stickyHitRate
        let stickySub = store.stats.map {
            "\($0.sticky.sessions) sessions · \($0.sticky.hits)h / \($0.sticky.misses)m"
        } ?? "No stats yet"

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
                return String(format: "%.0f%% used", pct)
            }
            if let rem = primaryBucket?.remaining {
                return "\(Formatters.tokens(rem))"
            }
            if let aiCredits = store.quota?.aiCreditsRemaining {
                return "\(Formatters.tokens(aiCredits))"
            }
            if let ok = store.quota?.ok {
                return ok ? "Available" : "Unavailable"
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
                parts.append(String(format: "%.0f%% used", pct))
            }
            if let reset = primaryBucket?.resetAt, !reset.isEmpty {
                parts.append("Reset \(Formatters.shortReset(reset))")
            }
            if parts.isEmpty, let tier = store.quota?.tier, !tier.isEmpty {
                parts.append(tier.uppercased())
            }
            if parts.isEmpty, !primaryIsAICredits, let aiCredits = store.quota?.aiCreditsRemaining {
                parts.append("AI \(Formatters.tokens(aiCredits))")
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

        return LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 14), count: 4), spacing: 14) {
            MetricCard(
                title: "Gateway",
                value: gatewayValue,
                subtitle: gatewaySubtitle,
                symbol: "waveform.path.ecg",
                tone: gatewayTone
            )
            MetricCard(
                title: "Concurrency",
                value: activeStr,
                subtitle: queueSub,
                symbol: "arrow.triangle.branch",
                tone: (conc?.queued ?? 0) > 0 ? .accent : .neutral,
                progress: concProgress
            )
            MetricCard(
                title: "Sticky Cache",
                value: stickyRate,
                subtitle: stickySub,
                symbol: "bolt",
                tone: .accent,
                progress: stickyProgress
            )
            MetricCard(
                title: "Account Quota",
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
                        Text(bucket.label)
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
                            Text("\(Formatters.tokens(rem)) credits")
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
            }
        }
    }

    private func modelBreakdownCard(palette: GeminiPalette) -> some View {
        SectionCard(
            title: "Model Telemetry & Latency",
            subtitle: "In-memory session counters with zero prompt or cookie logging",
            trailing: {
                if let totals = store.stats?.totals {
                    StatusBadge(
                        text: "\(totals.requestsTotal) req · avg \(Formatters.duration(ms: totals.avgLatencyMs))",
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
                                    text: "\(counters.requestsOK) ok · \(counters.requestsFailed) err",
                                    tone: counters.requestsFailed == 0 ? .positive : .warning
                                )
                                Spacer()
                                Text("avg \(Formatters.duration(ms: counters.avgLatencyMs))")
                                    .font(.system(size: 12.5))
                                    .monospacedDigit()
                                    .foregroundStyle(palette.textSecondary)
                                Text("in \(Formatters.tokens(counters.inputTokensEst)) · out \(Formatters.tokens(counters.outputTokensEst)) · cached \(Formatters.tokens(counters.cachedTokensEst))")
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
                Text("No completed requests recorded yet in this gateway session.")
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
                Label("Queue & Concurrency", systemImage: "slider.horizontal.3")
            }
            .buttonStyle(.geminiTonal)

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

            Button {
                navigateTo(.permissions)
            } label: {
                Label("Updates & Auth", systemImage: "checkmark.shield")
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

    private func degradedHealthSubtitle(_ health: GatewayHealth) -> String {
        var parts: [String] = []
        if let runMs = health.oldestRunningMs, runMs > 0 {
            parts.append("oldest running \(Formatters.duration(ms: runMs))")
        }
        if let qMs = health.oldestQueuedMs, qMs > 0 {
            parts.append("oldest queued \(Formatters.duration(ms: qMs))")
        }
        return parts.isEmpty ? "Gateway reported degraded health" : parts.joined(separator: " · ")
    }
}
