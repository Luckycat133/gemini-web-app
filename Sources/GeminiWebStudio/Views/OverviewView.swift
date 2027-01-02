import AppKit
import GeminiWebCoreKit
import SwiftUI

struct OverviewView: View {
    @Bindable var store: AppStore
    let navigateTo: (SidebarDestination) -> Void
    var openGatewayTab: ((GatewayTab) -> Void)? = nil
    @State private var copiedEndpoint = false
    @State private var copyEndpointTask: Task<Void, Never>? = nil
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.studioLang) var lang

    var body: some View {
        let palette = GeminiPalette(scheme: colorScheme)
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                compactStatusStrip(palette: palette)
                gatewayBanners(palette: palette)
                permissionSetupBanner(palette: palette)
                balancedOverviewRow(palette: palette)

                if let health = store.health, health.isDegraded {
                    let reasons = health.degradedReasons ?? []
                    SectionCard(title: lang.text(zh: "网关健康告警", en: "Gateway Health Attention"), subtitle: degradedHealthSubtitle(health), trailing: { InlineStatusDot(text: lang.text(zh: "需关注", en: "Degraded"), tone: .warning) }) {
                        if reasons.isEmpty {
                            Text(lang.text(zh: "网关当前返回状态「\(health.status)」。", en: "Gateway reported status \"\(health.status)\".")).font(.system(size: 13.5)).foregroundStyle(palette.textSecondary)
                        } else {
                            HStack(spacing: 12) { ForEach(reasons, id: \.self) { InlineStatusDot(text: Self.localizedDegradedReason($0, lang: lang), tone: .warning) } }
                        }
                    }
                }

                if let cooldowns = store.stats?.processSessionCooldowns, !cooldowns.isEmpty {
                    SectionCard(title: lang.text(zh: "模型冷却中", en: "Active Model Cooldowns")) {
                        HStack(spacing: 12) {
                            ForEach(cooldowns.sorted(by: { $0.key < $1.key }), id: \.key) { model, secs in
                                InlineStatusDot(text: lang.text(zh: "\(model): \(secs) 秒", en: "\(model): \(secs)s"), tone: .warning)
                            }
                        }
                    }
                }
                modelBreakdownCard(palette: palette)
                servicesSummaryRow(palette: palette)
            }
            .frame(maxWidth: 960, alignment: .leading).frame(maxWidth: .infinity)
            .padding(.horizontal, 28).padding(.top, 16).padding(.bottom, 28)
        }
        .onDisappear { copyEndpointTask?.cancel(); copyEndpointTask = nil }
    }

    private func compactStatusStrip(palette: GeminiPalette) -> some View {
        let isDegraded = store.isGatewayOnline && (store.health?.isDegraded == true)
        let dotTone: StatusTone = !store.isGatewayOnline ? .negative : (isDegraded ? .warning : .positive)
        let summary = !store.isGatewayOnline ? lang.text(zh: "本地网关已离线", en: "Local gateway offline")
            : [lang.text(zh: "本地网关运行中", en: "Local gateway running"), store.health.map { "v\($0.version)" }, store.stats.map { let up = Formatters.uptime($0.uptimeSeconds); return lang.text(zh: "运行 \(up)", en: "up \(up)") }].compactMap { $0 }.joined(separator: " · ")

        return HStack(spacing: 12) {
            InlineStatusDot(text: summary, tone: dotTone)
            HStack(spacing: 6) {
                Text(store.gatewayBaseURL).font(.system(size: 12, design: .monospaced)).foregroundStyle(palette.textTertiary).lineLimit(1).textSelection(.enabled)
                Button {
                    NSPasteboard.copyString(store.gatewayBaseURL)
                    copiedEndpoint = true
                    copyEndpointTask?.cancel()
                    copyEndpointTask = Task { try? await Task.sleep(for: .seconds(1.8)); if !Task.isCancelled { copiedEndpoint = false } }
                } label: {
                    Image(systemName: copiedEndpoint ? "checkmark" : "doc.on.doc").font(.system(size: 11, weight: .medium)).foregroundStyle(copiedEndpoint ? palette.positive : palette.textTertiary)
                }.buttonStyle(.plain).help(copiedEndpoint ? lang.text(zh: "已复制", en: "Copied") : lang.text(zh: "复制地址", en: "Copy URL"))
            }.padding(.horizontal, 9).padding(.vertical, 4).studioSurface(palette, cornerRadius: 7, lineWidth: 0.6)
            Spacer()
            if let tier = store.quota?.tier, !tier.isEmpty { Text(tier.uppercased()).font(.system(size: 11, weight: .medium)).foregroundStyle(palette.textTertiary) }
            Button(lang.text(zh: "接入应用", en: "Connect Apps")) { navigateTo(.connect) }.buttonStyle(.geminiPrimaryCompact)
        }.padding(.horizontal, 16).padding(.vertical, 11).studioSurface(palette, cornerRadius: 12, elevated: false)
    }

    private func overviewBannerRow<Trailing: View>(icon: String, iconColor: Color, message: String, border: Color, height: CGFloat = 48, palette: GeminiPalette, @ViewBuilder trailing: () -> Trailing) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon).font(.system(size: 15)).foregroundStyle(iconColor)
            Text(message).font(.system(size: 12.5, weight: .medium)).foregroundStyle(palette.textPrimary).lineLimit(1)
            Spacer(minLength: 6)
            trailing()
        }
        .padding(.horizontal, 14).frame(height: height)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(palette.surface))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(border, lineWidth: 0.75))
    }

    @ViewBuilder
    private func gatewayBanners(palette: GeminiPalette) -> some View {
        let apiMod = store.modules.first { $0.kind == .api }, apiBusy = store.mutatingModules.contains(.api)
        if !store.isGatewayOnline {
            overviewBannerRow(icon: "bolt.slash.circle.fill", iconColor: palette.warning, message: lang.text(zh: "本地网关当前未运行或无法连接，可一键启动服务或查看运行日志排查。", en: "Local gateway is offline or unreachable — start the service or inspect Service Logs."), border: palette.warning.opacity(0.32), palette: palette) {
                if apiMod?.binaryInstalled == true {
                    Button { Task { await store.performModuleAction(.api, action: .start) } } label: {
                        if apiBusy { ProgressView().controlSize(.small) } else { Text(lang.text(zh: "启动网关", en: "Start Gateway")) }
                    }.buttonStyle(.geminiPrimaryCompact).disabled(apiBusy)
                } else {
                    Button(lang.text(zh: "前往服务管理", en: "Open Service")) { openGatewayTab?(.service) ?? navigateTo(.gateway) }.buttonStyle(.geminiPrimaryCompact)
                }
                Button(lang.text(zh: "查看日志", en: "View Logs")) { openGatewayTab?(.logs) ?? navigateTo(.gateway) }.buttonStyle(.geminiTonalCompact)
            }
        } else if let health = store.health {
            if !["ok", "ready"].contains(health.authStatus.lowercased()) {
                let suffix = health.authReason.map { $0.isEmpty ? "" : " · \($0)" } ?? ""
                overviewBannerRow(icon: "key.slash.fill", iconColor: palette.warning, message: lang.text(zh: "网关会话凭据异常（\(health.authStatus)\(suffix)），请刷新浏览器 Cookie。", en: "Gateway session auth needs attention (\(health.authStatus)\(suffix)) — refresh browser cookies."), border: palette.warning.opacity(0.32), palette: palette) {
                    Button { Task { await store.refreshCookiesNow() } } label: {
                        if store.isRefreshingCookies { ProgressView().controlSize(.small) } else { Text(lang.text(zh: "刷新 Cookie", en: "Refresh Cookies")) }
                    }.buttonStyle(.geminiPrimaryCompact).disabled(store.isRefreshingCookies)
                    Button(lang.text(zh: "授权与凭据", en: "Auth & Access")) { navigateTo(.settings) }.buttonStyle(.geminiTonalCompact)
                }
            }
            if let reserve = health.quotaReserve, reserve.protected {
                let detail = [
                    reserve.remainingPercent.map { lang.text(zh: "剩余 \(Int($0.rounded()))%", en: "\(Int($0.rounded()))% left") },
                    lang.text(zh: "保留阈值 \(Int(reserve.reservePercent.rounded()))%", en: "\(Int(reserve.reservePercent.rounded()))% reserve"),
                    reserve.resetAt.flatMap { let t = $0.trimmingCharacters(in: .whitespacesAndNewlines); return t.isEmpty ? nil : lang.text(zh: "重置 \(Formatters.shortReset(t))", en: "Reset \(Formatters.shortReset(t))") },
                ].compactMap { $0 }.joined(separator: " · ")
                overviewBannerRow(icon: "shield.lefthalf.filled", iconColor: palette.warning, message: lang.text(zh: "低配额保护已生效，防止 Gemini.app 模型降级。", en: "Low-quota reserve guard active to protect Gemini.app from downgrade."), border: palette.warning.opacity(0.32), height: 44, palette: palette) {
                    Text(detail).font(.system(size: 11.5, weight: .medium)).monospacedDigit().foregroundStyle(palette.textSecondary).lineLimit(1)
                }
            }
            if let guardState = health.accountAbuseGuard, guardState.needsAttention {
                let msg = guardState.paused
                    ? lang.text(zh: "上游风控保护暂停中（剩余 \(max(1, guardState.pauseRemainingSeconds)) 秒），网关将自动恢复。", en: "Upstream abuse guard paused (\(max(1, guardState.pauseRemainingSeconds))s remaining) — gateway will resume automatically.")
                    : (guardState.isClean == false
                        ? lang.text(zh: "检测到上游账号异常信号，请检查运行日志或降低并发。", en: "Upstream account safety signal detected — inspect Service Logs or reduce concurrency.")
                        : lang.text(zh: "上游连续拦截 \(guardState.upstreamBlockStreak) 次，网关正在自动保护。", en: "Upstream block streak (\(guardState.upstreamBlockStreak)) — gateway protection active."))
                overviewBannerRow(icon: "exclamationmark.shield.fill", iconColor: palette.warning, message: msg, border: palette.warning.opacity(0.32), height: 44, palette: palette) {
                    Button(lang.text(zh: "查看日志", en: "View Logs")) { openGatewayTab?(.logs) ?? navigateTo(.gateway) }.buttonStyle(.geminiTonalCompact)
                }
            }
        }
    }

    @ViewBuilder
    private func permissionSetupBanner(palette: GeminiPalette) -> some View {
        let axOK = store.permissions?.accessibilityTrusted ?? store.isPermissionGranted(.accessibility)
        let fdaOK = store.permissions?.chromeCookiesReadable ?? store.isPermissionGranted(.fullDiskAccess)
        if !axOK || !fdaOK {
            let msg = (!axOK && !fdaOK) ? lang.text(zh: "完成 macOS 权限批准以启用原生自动批准与无感 Cookie 刷新", en: "Approve macOS permissions for native auto-approval & cookie refresh")
                : (!axOK ? lang.text(zh: "批准辅助功能以启用原生自动批准", en: "Grant Accessibility for native auto-approval")
                    : lang.text(zh: "批准完全磁盘访问以启用后台无感 Cookie 刷新", en: "Grant Full Disk Access for zero-prompt background cookie refresh"))
            overviewBannerRow(icon: "shield.lefthalf.filled.badge.checkmark", iconColor: palette.textSecondary, message: msg, border: palette.glassStroke, palette: palette) {
                if !axOK { Button(lang.text(zh: "批准辅助功能", en: "Grant Accessibility")) { PermissionGuideWindowController.shared.present(kind: .accessibility, store: store) }.buttonStyle(.geminiPrimaryCompact) }
                if !fdaOK { Button(lang.text(zh: "批准完全磁盘访问", en: "Grant Full Disk Access")) { PermissionGuideWindowController.shared.present(kind: .fullDiskAccess, store: store) }.buttonStyle(.geminiTonalCompact) }
            }
        }
    }

    private func balancedOverviewRow(palette: GeminiPalette) -> some View {
        let buckets = Array((store.quota?.buckets ?? []).prefix(2))
        let conc = store.queue?.concurrency ?? store.health?.concurrency
        let concSub = conc.flatMap { $0.queued > 0 ? lang.text(zh: "排队中 \($0.queued)", en: "Queued \($0.queued)") : nil }
        let totals = store.stats?.totals
        let hitSub = totals.flatMap { ($0.stickyHits + $0.stickyMisses) > 0 ? lang.text(zh: "命中 \($0.stickyHits) · 未命中 \($0.stickyMisses)", en: "\($0.stickyHits) hits · \($0.stickyMisses) misses") : nil }
        let totalRetries = (totals?.toolAmnesiaRetries ?? 0) + (totals?.cannedRefusalRetries ?? 0)
        let reqSub: String? = totalRetries > 0 ? lang.text(zh: "自愈重试 \(totalRetries) 次", en: "\(totalRetries) retries")
            : store.stats.flatMap { $0.sticky.sessions > 0 ? lang.text(zh: "\($0.sticky.sessions) 个活跃会话", en: "\($0.sticky.sessions) active sessions") : nil }
        let ttftSub = totals?.avgTtftMs.flatMap { $0 > 0 ? "TTFT \(Formatters.duration(ms: $0))" : nil }

        return HStack(alignment: .top, spacing: 14) {
            SectionCard(title: lang.text(zh: "账号配额", en: "Account Quota"), fillHeight: true, trailing: {
                if store.health?.quotaReserve?.protected == true { StatusBadge(text: lang.text(zh: "配额保护中", en: "Reserve Guard"), tone: .warning) }
            }) {
                if buckets.isEmpty {
                    Text(store.quota?.error ?? lang.text(zh: "暂无配额数据", en: "No quota data")).font(.system(size: 12.5)).foregroundStyle(palette.textTertiary)
                } else {
                    VStack(spacing: 12) {
                        ForEach(buckets) { bucket in
                            let remPct: Double? = bucket.usagePercentage.map { max(0, min(100, 100.0 - $0)) }
                                ?? (bucket.remaining.flatMap { rem in bucket.limit.flatMap { $0 > 0 ? max(0, min(100, Double(rem) / Double($0) * 100.0)) : nil } })
                            VStack(alignment: .leading, spacing: 5) {
                                HStack {
                                    Text(Self.localizedBucketLabel(bucket.label, lang: lang)).font(.system(size: 12.5, weight: .medium)).foregroundStyle(palette.textSecondary)
                                    Spacer()
                                    if let remPct { Text(lang.text(zh: "剩余 \(Int(remPct.rounded()))%", en: "\(Int(remPct.rounded()))% left")).font(.system(size: 13, weight: .semibold)).monospacedDigit().foregroundStyle(palette.textPrimary) }
                                    if let reset = bucket.resetAt, !reset.isEmpty { Text(lang.text(zh: "重置 \(Formatters.shortReset(reset))", en: "Reset \(Formatters.shortReset(reset))")).font(.system(size: 11.5)).foregroundStyle(palette.textTertiary) }
                                }
                                if let remPct { ProportionalBar(fraction: remPct / 100.0, fill: remPct < 15 ? palette.warning : palette.blue, height: 5) }
                            }
                        }
                    }
                }
            }.frame(maxWidth: .infinity, maxHeight: .infinity)

            SectionCard(title: lang.text(zh: "实时负载", en: "Live Load"), fillHeight: true, trailing: {
                Button(lang.text(zh: "队列 ›", en: "Queue ›")) { openGatewayTab?(.queue) }.font(.system(size: 12)).buttonStyle(.geminiGhost)
            }) {
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                    StudioMetricTile(label: lang.text(zh: "并发", en: "Concurrency"), value: conc.map { "\($0.active)/\($0.max)" } ?? "—", caption: concSub)
                    StudioMetricTile(label: lang.text(zh: "缓存命中", en: "Cache Hit"), value: totals.map { Formatters.percent($0.stickyHitRate) } ?? "—", caption: hitSub)
                    StudioMetricTile(label: lang.text(zh: "总请求", en: "Total Req"), value: totals.map { "\($0.requestsTotal)" } ?? "—", caption: reqSub)
                    StudioMetricTile(label: lang.text(zh: "均耗时", en: "Avg Latency"), value: totals.map { Formatters.duration(ms: $0.avgLatencyMs) } ?? "—", caption: ttftSub)
                }
            }.frame(maxWidth: .infinity, maxHeight: .infinity)
        }.fixedSize(horizontal: false, vertical: true)
    }
}
