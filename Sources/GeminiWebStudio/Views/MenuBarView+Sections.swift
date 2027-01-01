import AppKit
import GeminiWebCoreKit
import SwiftUI

extension MenuBarView {
    func kpiStrip(palette: GeminiPalette, lang: ResolvedStudioLanguage) -> some View {
        let conc = store.queue?.concurrency ?? store.health?.concurrency
        let activeVal = conc.map { c in
            c.queued > 0
                ? lang.text(zh: "\(c.active)/\(c.max) · 排\(c.queued)", en: "\(c.active)/\(c.max) · \(c.queued)q")
                : "\(c.active) / \(c.max)"
        } ?? "—"

        let reqVal = store.stats.map { "\($0.totals.requestsTotal)" } ?? "—"
        let reqSub: String? = store.stats.map { s in
            if s.totals.requestsFailed > 0 {
                return lang.text(zh: "\(s.totals.requestsFailed) 失败", en: "\(s.totals.requestsFailed) err")
            }
            return lang.text(
                zh: "缓存 \(Formatters.percent(s.totals.stickyHitRate))",
                en: "\(Formatters.percent(s.totals.stickyHitRate)) hit"
            )
        }

        let latencyVal: String = {
            guard let avg = store.stats?.totals.avgLatencyMs,
                  (store.stats?.totals.requestsTotal ?? 0) > 0
            else { return "—" }
            return Formatters.duration(ms: avg)
        }()

        return HStack(spacing: 0) {
            kpiCell(
                label: lang.text(zh: "并发 / 排队", en: "Active"),
                value: activeVal,
                sub: conc.map { c in
                    c.queued > 0
                        ? lang.text(zh: "排队中", en: "queued")
                        : lang.text(zh: "空闲槽位", en: "slots")
                },
                palette: palette
            )
            Rectangle()
                .fill(palette.dividerSubtle)
                .frame(width: 0.5)
                .padding(.vertical, 8)
            kpiCell(
                label: lang.text(zh: "总请求", en: "Requests"),
                value: reqVal,
                sub: reqSub,
                subAccent: (store.stats?.totals.requestsFailed ?? 0) > 0 ? palette.warning : nil,
                palette: palette
            )
            Rectangle()
                .fill(palette.dividerSubtle)
                .frame(width: 0.5)
                .padding(.vertical, 8)
            kpiCell(
                label: lang.text(zh: "平均延迟", en: "Avg Latency"),
                value: latencyVal,
                sub: {
                    if let ttft = store.stats?.totals.avgTtftMs, ttft > 0 {
                        return "TTFT \(Formatters.duration(ms: ttft))"
                    }
                    return store.stats.map { Formatters.uptime($0.uptimeSeconds) }
                }(),
                subAccent: (store.stats?.totals.avgTtftMs ?? 0) > 0 ? palette.blue : nil,
                palette: palette
            )
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(.vertical, 10)
        .background(palette.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(palette.cardBorderGradient, lineWidth: 0.75)
        )
    }

    private func kpiCell(
        label: String,
        value: String,
        sub: String?,
        subAccent: Color? = nil,
        palette: GeminiPalette
    ) -> some View {
        VStack(alignment: .leading, spacing: 2.5) {
            Text(label)
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(palette.textTertiary)
                .lineLimit(1)
            Text(value)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(palette.textPrimary)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.82)
            if let sub, !sub.isEmpty {
                Text(sub)
                    .font(.system(size: 10, weight: .regular))
                    .foregroundStyle(subAccent ?? palette.textTertiary)
                    .monospacedDigit()
                    .lineLimit(1)
            }
        }
        .padding(.horizontal, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    func endpointBar(palette: GeminiPalette, lang: ResolvedStudioLanguage) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "network")
                .font(.system(size: 11.5))
                .foregroundStyle(palette.textTertiary)
            Text(store.gatewayBaseURL)
                .font(.system(size: 11.5, design: .monospaced))
                .foregroundStyle(palette.textSecondary)
                .lineLimit(1)
                .truncationMode(.middle)
            Spacer(minLength: 4)
            Button {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(store.gatewayBaseURL, forType: .string)
                copiedEndpoint = true
                copyResetTask?.cancel()
                copyResetTask = Task {
                    try? await Task.sleep(for: .seconds(1.5))
                    guard !Task.isCancelled else { return }
                    copiedEndpoint = false
                }
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: copiedEndpoint ? "checkmark" : "doc.on.doc")
                        .font(.system(size: 10.5, weight: .medium))
                    Text(copiedEndpoint ? lang.text(zh: "已复制", en: "Copied") : lang.text(zh: "复制", en: "Copy"))
                        .font(.system(size: 11, weight: .medium))
                }
                .foregroundStyle(copiedEndpoint ? palette.positive : palette.textSecondary)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(palette.surfaceChip, in: Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(
                copiedEndpoint
                    ? lang.text(zh: "已复制网关地址", en: "Gateway URL copied")
                    : lang.text(zh: "复制网关地址", en: "Copy gateway URL")
            )
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .background(palette.surface, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(palette.cardBorderGradient, lineWidth: 0.75)
        )
    }

    func servicesCard(palette: GeminiPalette, lang: ResolvedStudioLanguage) -> some View {
        VStack(spacing: 0) {
            ForEach(Array(serviceModules.enumerated()), id: \.element.id) { idx, mod in
                if idx > 0 {
                    Rectangle()
                        .fill(palette.dividerSubtle)
                        .frame(height: 0.5)
                        .padding(.horizontal, 12)
                }
                HStack(spacing: 9) {
                    Circle()
                        .fill(moduleDotColor(mod.state, palette: palette))
                        .frame(width: 6.5, height: 6.5)

                    VStack(alignment: .leading, spacing: 1) {
                        Text(localizedModuleName(mod.kind, lang: lang))
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundStyle(palette.textPrimary)
                            .lineLimit(1)
                        Text(moduleSubtext(mod, lang: lang))
                            .font(.system(size: 10.5))
                            .foregroundStyle(palette.textTertiary)
                            .monospacedDigit()
                            .lineLimit(1)
                    }

                    Spacer(minLength: 6)

                    if store.mutatingModules.contains(mod.kind) {
                        ProgressView().controlSize(.small)
                    } else if mod.state == .running {
                        Button(lang.text(zh: "停止", en: "Stop")) {
                            Task { await store.performModuleAction(mod.kind, action: .stop) }
                        }
                        .buttonStyle(.geminiTonalCompact)
                    } else if mod.binaryInstalled {
                        Button(lang.text(zh: "启动", en: "Start")) {
                            Task { await store.performModuleAction(mod.kind, action: .start) }
                        }
                        .buttonStyle(.geminiPrimaryCompact)
                    } else {
                        Button(lang.text(zh: "安装", en: "Install")) {
                            Task { await store.installModuleCLI(mod.kind) }
                        }
                        .buttonStyle(.geminiTonalCompact)
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 9)
            }
        }
        .background(palette.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(palette.cardBorderGradient, lineWidth: 0.75)
        )
    }

    private func moduleDotColor(_ state: ModuleInstallState, palette: GeminiPalette) -> Color {
        switch state {
        case .running: return palette.positive
        case .configured: return palette.blue
        case .stopped: return palette.warning
        case .notInstalled: return palette.textTertiary
        }
    }

    private func moduleSubtext(_ mod: ModuleStatus, lang: ResolvedStudioLanguage) -> String {
        switch mod.state {
        case .running:
            var parts: [String] = [lang.text(zh: "运行中", en: "Running")]
            if let pid = mod.pid { parts.append("PID \(pid)") }
            return parts.joined(separator: " · ")
        case .stopped:
            return lang.text(zh: "已停止", en: "Stopped")
        case .configured:
            return lang.text(zh: "已就绪", en: "Ready")
        case .notInstalled:
            return lang.text(zh: "未安装", en: "Not installed")
        }
    }

    private func localizedModuleName(_ kind: ModuleKind, lang: ResolvedStudioLanguage) -> String {
        switch kind {
        case .api: return lang.text(zh: "API 网关", en: "API Gateway")
        case .mcp: return lang.text(zh: "MCP 服务", en: "MCP Server")
        case .approve: return lang.text(zh: "Mac 自动批准器", en: "Mac Auto-Approver")
        }
    }
}
