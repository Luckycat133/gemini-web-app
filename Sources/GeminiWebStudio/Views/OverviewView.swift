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

    @ViewBuilder
    private func gatewayAttentionBanner(palette: GeminiPalette) -> some View {
        let apiMod = store.modules.first(where: { $0.kind == .api })
        let apiBusy = store.mutatingModules.contains(.api)
        if !store.isGatewayOnline {
            HStack(spacing: 10) {
                Image(systemName: "bolt.slash.circle.fill")
                    .font(.system(size: 15))
                    .foregroundStyle(palette.warning)

                Text(
                    lang.text(
                        zh: "本地网关当前未运行或无法连接，可一键启动服务或查看运行日志排查。",
                        en: "Local gateway is offline or unreachable — start the service or inspect Service Logs."
                    )
                )
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(palette.textPrimary)
                .lineLimit(1)

                Spacer(minLength: 6)

                if apiMod?.binaryInstalled == true {
                    Button {
                        Task { await store.performModuleAction(.api, action: .start) }
                    } label: {
                        if apiBusy {
                            ProgressView().controlSize(.small)
                        } else {
                            Text(lang.text(zh: "启动网关", en: "Start Gateway"))
                        }
                    }
                    .buttonStyle(.geminiPrimaryCompact)
                    .disabled(apiBusy)
                } else {
                    Button {
                        navigateTo(.modules)
                    } label: {
                        Text(lang.text(zh: "前往服务模块", en: "Open Modules"))
                    }
                    .buttonStyle(.geminiPrimaryCompact)
                }

                Button {
                    navigateTo(.logs)
                } label: {
                    Text(lang.text(zh: "查看日志", en: "View Logs"))
                }
                .buttonStyle(.geminiTonalCompact)
            }
            .padding(.horizontal, 14)
            .frame(height: 48)
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(palette.surface)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(palette.glassStroke, lineWidth: 0.5)
            )
        } else if let health = store.health,
                  !["ok", "ready"].contains(health.authStatus.lowercased()) {
            let reasonSuffix = health.authReason.map { $0.isEmpty ? "" : " · \($0)" } ?? ""
            HStack(spacing: 10) {
                Image(systemName: "key.slash.fill")
                    .font(.system(size: 15))
                    .foregroundStyle(palette.warning)

                Text(
                    lang.text(
                        zh: "网关会话凭据异常（\(health.authStatus)\(reasonSuffix)），请刷新浏览器 Cookie。",
                        en: "Gateway session auth needs attention (\(health.authStatus)\(reasonSuffix)) — refresh browser cookies."
                    )
                )
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(palette.textPrimary)
                .lineLimit(1)

                Spacer(minLength: 6)

                Button {
                    Task { await store.refreshCookiesNow() }
                } label: {
                    if store.isRefreshingCookies {
                        ProgressView().controlSize(.small)
                    } else {
                        Text(lang.text(zh: "刷新 Cookie", en: "Refresh Cookies"))
                    }
                }
                .buttonStyle(.geminiPrimaryCompact)
                .disabled(store.isRefreshingCookies)

                Button {
                    navigateTo(.access)
                } label: {
                    Text(lang.text(zh: "授权与凭据", en: "Auth & Access"))
                }
                .buttonStyle(.geminiTonalCompact)
            }
            .padding(.horizontal, 14)
            .frame(height: 48)
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(palette.surface)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(palette.glassStroke, lineWidth: 0.5)
            )
        }
    }

    @ViewBuilder
    private func permissionSetupBanner(palette: GeminiPalette) -> some View {
        let axOK = store.permissions?.accessibilityTrusted ?? store.isPermissionGranted(.accessibility)
        let fdaOK = store.permissions?.chromeCookiesReadable ?? store.isPermissionGranted(.fullDiskAccess)
        if !axOK || !fdaOK {
            HStack(spacing: 10) {
                Image(systemName: "shield.lefthalf.filled.badge.checkmark")
                    .font(.system(size: 15))
                    .foregroundStyle(palette.textSecondary)

                Text(
                    (!axOK && !fdaOK)
                        ? lang.text(
                            zh: "完成 macOS 权限批准以启用原生自动批准与无感 Cookie 刷新",
                            en: "Approve macOS permissions for native auto-approval & cookie refresh"
                        )
                        : (!axOK
                            ? lang.text(
                                zh: "批准辅助功能以启用原生自动批准",
                                en: "Grant Accessibility for native auto-approval"
                            )
                            : lang.text(
                                zh: "批准完全磁盘访问以启用后台无感 Cookie 刷新",
                                en: "Grant Full Disk Access for zero-prompt background cookie refresh"
                            ))
                )
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(palette.textPrimary)
                .lineLimit(1)

                Spacer(minLength: 6)

                if !axOK {
                    Button {
                        PermissionGuideWindowController.shared.present(kind: .accessibility, store: store)
                    } label: {
                        Text(lang.text(zh: "批准辅助功能", en: "Grant Accessibility"))
                    }
                    .buttonStyle(.geminiPrimaryCompact)
                }

                if !fdaOK {
                    Button {
                        PermissionGuideWindowController.shared.present(kind: .fullDiskAccess, store: store)
                    } label: {
                        Text(lang.text(zh: "批准完全磁盘访问", en: "Grant Full Disk Access"))
                    }
                    .buttonStyle(.geminiTonalCompact)
                }
            }
            .padding(.horizontal, 14)
            .frame(height: 48)
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(palette.surface)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(palette.glassStroke, lineWidth: 0.5)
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

    private func quotaBucketsStrip(buckets: [QuotaBucket], palette: GeminiPalette) -> some View {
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

    private func modelColor(_ model: String, palette: GeminiPalette) -> Color {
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
