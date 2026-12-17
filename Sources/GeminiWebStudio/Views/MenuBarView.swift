import AppKit
import GeminiWebCoreKit
import SwiftUI

struct MenuBarView: View {
    @Bindable var store: AppStore
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Gemini Web Studio")
                        .font(.headline)
                    Text(store.gatewayBaseURL)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                let isDegraded = store.isGatewayOnline && (store.health?.isDegraded == true)
                StatusBadge(
                    text: !store.isGatewayOnline ? "Offline" : (isDegraded ? "Degraded" : "Online"),
                    tone: !store.isGatewayOnline ? .negative : (isDegraded ? .warning : .positive)
                )
            }

            Divider()

            HStack(spacing: 12) {
                let conc = store.queue?.concurrency ?? store.health?.concurrency
                miniStat(
                    label: "Active / Queue",
                    value: conc.map { "\($0.active)/\($0.max) · \($0.queued)q" } ?? "—"
                )
                miniStat(
                    label: "Sticky Hit",
                    value: store.stats.map { Formatters.percent($0.totals.stickyHitRate) } ?? "—"
                )
                miniStat(
                    label: "Requests",
                    value: store.stats.map { "\($0.totals.requestsTotal)" } ?? "—"
                )
            }

            if !store.modules.isEmpty {
                Divider()
                VStack(spacing: 6) {
                    ForEach(store.modules.filter { $0.kind != .mcp }) { mod in
                        HStack {
                            Image(systemName: mod.kind.symbolName)
                                .foregroundStyle(.secondary)
                                .frame(width: 18)
                            Text(mod.kind.displayName)
                                .font(.callout)
                            Spacer()
                            if store.mutatingModules.contains(mod.kind) {
                                ProgressView().controlSize(.small)
                            } else if mod.state == .running {
                                Button("Stop") {
                                    Task { await store.performModuleAction(mod.kind, action: .stop) }
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                            } else if mod.binaryInstalled {
                                Button("Start") {
                                    Task { await store.performModuleAction(mod.kind, action: .start) }
                                }
                                .buttonStyle(.borderedProminent)
                                .controlSize(.small)
                            } else {
                                Text("Not installed")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }

            Divider()

            VStack(spacing: 6) {
                Button {
                    Task { await store.refreshCookiesNow() }
                } label: {
                    HStack {
                        Image(systemName: "key.radiowaves.forward")
                        Text(store.isRefreshingCookies ? "Refreshing Cookies…" : "Refresh Cookies Now")
                        Spacer()
                    }
                }
                .buttonStyle(.bordered)
                .disabled(store.isRefreshingCookies)

                Button {
                    openWindow(id: "dashboard")
                    NSApp.activate(ignoringOtherApps: true)
                } label: {
                    HStack {
                        Image(systemName: "macwindow")
                        Text("Open Dashboard")
                        Spacer()
                    }
                }
                .buttonStyle(.borderedProminent)
            }

            HStack {
                TimelineView(.periodic(from: .now, by: 5)) { context in
                    Text("Updated \(Formatters.relativeTime(store.lastUpdatedAt, relativeTo: context.date))")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("Quit") {
                    NSApp.terminate(nil)
                }
                .buttonStyle(.plain)
                .font(.caption)
                .foregroundStyle(.secondary)
            }
        }
        .padding(14)
        .frame(width: 310)
        .task {
            store.startPolling()
        }
    }

    private func miniStat(label: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(.caption2)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.callout.weight(.semibold))
                .monospacedDigit()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
