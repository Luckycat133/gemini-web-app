import AppKit
import GeminiWebCoreKit
import SwiftUI

struct MenuBarView: View {
    @Bindable var store: AppStore
    @Environment(\.openWindow) private var openWindow
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let palette = GeminiPalette(scheme: colorScheme)
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                GeminiSparkleView(size: 20)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Gemini Studio")
                        .font(.system(size: 14, weight: .semibold, design: .rounded))
                        .foregroundStyle(palette.textPrimary)
                    Text(store.gatewayBaseURL)
                        .font(.caption2)
                        .foregroundStyle(palette.textSecondary)
                        .monospaced()
                }
                Spacer()
                let isDegraded = store.isGatewayOnline && (store.health?.isDegraded == true)
                StatusBadge(
                    text: !store.isGatewayOnline ? "Offline" : (isDegraded ? "Degraded" : "Online"),
                    tone: !store.isGatewayOnline ? .negative : (isDegraded ? .warning : .positive)
                )
            }

            HStack(spacing: 10) {
                let conc = store.queue?.concurrency ?? store.health?.concurrency
                miniStat(
                    label: "Active / Queue",
                    value: conc.map { "\($0.active)/\($0.max) · \($0.queued)q" } ?? "—",
                    palette: palette
                )
                miniStat(
                    label: "Sticky Hit",
                    value: store.stats.map { Formatters.percent($0.totals.stickyHitRate) } ?? "—",
                    palette: palette
                )
                miniStat(
                    label: "Requests",
                    value: store.stats.map { "\($0.totals.requestsTotal)" } ?? "—",
                    palette: palette
                )
            }
            .padding(12)
            .background(palette.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(palette.border, lineWidth: 1))

            if !store.modules.isEmpty {
                VStack(spacing: 8) {
                    ForEach(store.modules.filter { $0.kind != .mcp }) { mod in
                        HStack {
                            Image(systemName: mod.kind.symbolName)
                                .foregroundStyle(palette.textSecondary)
                                .frame(width: 18)
                            Text(mod.kind.displayName)
                                .font(.callout)
                                .foregroundStyle(palette.textPrimary)
                            Spacer()
                            if store.mutatingModules.contains(mod.kind) {
                                ProgressView().controlSize(.small)
                            } else if mod.state == .running {
                                Button("Stop") {
                                    Task { await store.performModuleAction(mod.kind, action: .stop) }
                                }
                                .buttonStyle(.geminiTonalCompact)
                            } else if mod.binaryInstalled {
                                Button("Start") {
                                    Task { await store.performModuleAction(mod.kind, action: .start) }
                                }
                                .buttonStyle(.geminiPrimaryCompact)
                            } else {
                                Text("Not installed")
                                    .font(.caption2)
                                    .foregroundStyle(palette.textTertiary)
                            }
                        }
                    }
                }
                .padding(.horizontal, 4)
            }

            VStack(spacing: 8) {
                Button {
                    Task { await store.refreshCookiesNow() }
                } label: {
                    HStack {
                        Image(systemName: "key.radiowaves.forward")
                        Text(store.isRefreshingCookies ? "Refreshing Cookies…" : "Refresh Cookies Now")
                        Spacer()
                    }
                }
                .buttonStyle(.geminiTonal)
                .disabled(store.isRefreshingCookies)

                Button {
                    openWindow(id: "dashboard")
                    NSApp.activate(ignoringOtherApps: true)
                } label: {
                    HStack {
                        Image(systemName: "macwindow")
                        Text("Open Studio")
                        Spacer()
                    }
                }
                .buttonStyle(.geminiPrimary)
            }

            HStack {
                TimelineView(.periodic(from: .now, by: 5)) { context in
                    Text("Synced \(Formatters.relativeTime(store.lastUpdatedAt, relativeTo: context.date))")
                        .font(.caption2)
                        .foregroundStyle(palette.textTertiary)
                }
                Spacer()
                Button("Quit") {
                    NSApp.terminate(nil)
                }
                .buttonStyle(.plain)
                .font(.caption)
                .foregroundStyle(palette.textSecondary)
            }
        }
        .padding(16)
        .frame(width: 320)
        .background(palette.canvas)
        .task {
            store.startPolling()
        }
    }

    private func miniStat(label: String, value: String, palette: GeminiPalette) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(.caption2)
                .foregroundStyle(palette.textSecondary)
            Text(value)
                .font(.callout.weight(.semibold))
                .foregroundStyle(palette.textPrimary)
                .monospacedDigit()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
