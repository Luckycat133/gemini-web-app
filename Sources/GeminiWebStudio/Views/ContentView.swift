import GeminiWebCoreKit
import SwiftUI

enum SidebarDestination: String, CaseIterable, Identifiable {
    case overview
    case queue
    case modules
    case logs
    case permissions

    var id: String { rawValue }

    var title: String {
        switch self {
        case .overview: return "Overview"
        case .queue: return "Queue & Scheduler"
        case .modules: return "Modules"
        case .logs: return "Logs & Requests"
        case .permissions: return "Permissions & Auth"
        }
    }

    var symbol: String {
        switch self {
        case .overview: return "gauge.with.dots.needle.67percent"
        case .queue: return "list.bullet.rectangle.portrait"
        case .modules: return "square.stack.3d.up"
        case .logs: return "doc.text.magnifyingglass"
        case .permissions: return "lock.shield"
        }
    }
}

struct ContentView: View {
    @Bindable var store: AppStore
    @State private var selection: SidebarDestination = .overview

    var body: some View {
        NavigationSplitView {
            List(SidebarDestination.allCases, selection: $selection) { item in
                HStack {
                    Label(item.title, systemImage: item.symbol)
                    Spacer()
                    if item == .queue {
                        let pending = (store.queue?.concurrency.active ?? 0) + (store.queue?.concurrency.queued ?? 0)
                        if pending > 0 {
                            Text("\(pending)")
                                .font(.caption2.weight(.semibold))
                                .monospacedDigit()
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Color.blue.opacity(0.18), in: Capsule())
                                .foregroundStyle(.blue)
                        }
                    }
                }
                .tag(item)
            }
            .navigationSplitViewColumnWidth(min: 190, ideal: 215, max: 250)
            .safeAreaInset(edge: .bottom) {
                VStack(alignment: .leading, spacing: 6) {
                    Divider()
                    let isDegraded = store.isGatewayOnline && (store.health?.isDegraded == true)
                    HStack(spacing: 6) {
                        Circle()
                            .fill(!store.isGatewayOnline ? Color.red : (isDegraded ? Color.orange : Color.green))
                            .frame(width: 8, height: 8)
                        Text(!store.isGatewayOnline ? "Gateway Offline" : (isDegraded ? "Gateway Degraded" : "Gateway Online"))
                            .font(.caption.weight(.medium))
                        Spacer()
                        if let v = store.health?.version {
                            Text("v\(v)")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                    TimelineView(.periodic(from: .now, by: 5)) { context in
                        Text("Updated \(Formatters.relativeTime(store.lastUpdatedAt, relativeTo: context.date))")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
            }
        } detail: {
            VStack(spacing: 0) {
                if let banner = store.lastBanner {
                    HStack(spacing: 8) {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundStyle(.green)
                        Text(banner)
                            .font(.callout)
                        Spacer()
                        Button("Dismiss") { store.clearBanner() }
                            .buttonStyle(.borderless)
                            .font(.caption)
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                    .background(Color.green.opacity(0.12))
                }
                if let err = store.lastError {
                    HStack(spacing: 8) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange)
                        Text(err)
                            .font(.callout)
                            .lineLimit(2)
                        Spacer()
                        Button("Dismiss") { store.clearError() }
                            .buttonStyle(.borderless)
                            .font(.caption)
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                    .background(Color.orange.opacity(0.14))
                }

                detailView
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .navigationTitle(selection.title)
            .toolbar {
                ToolbarItemGroup(placement: .primaryAction) {
                    let isDegraded = store.isGatewayOnline && (store.health?.isDegraded == true)
                    StatusBadge(
                        text: !store.isGatewayOnline ? "Offline" : (isDegraded ? "Degraded" : "Connected"),
                        tone: !store.isGatewayOnline ? .negative : (isDegraded ? .warning : .positive)
                    )
                    Button {
                        Task { await store.refreshCookiesNow() }
                    } label: {
                        if store.isRefreshingCookies {
                            ProgressView().controlSize(.small)
                        } else {
                            Label("Refresh Cookies", systemImage: "key.radiowaves.forward")
                        }
                    }
                    .disabled(store.isRefreshingCookies)
                    .help("Refresh Chrome browser cookies for Gemini Web")

                    Button {
                        Task { await store.refreshAll() }
                    } label: {
                        Label("Refresh", systemImage: "arrow.clockwise")
                    }
                    .help("Refresh status, queue, modules, and logs")
                }
            }
        }
    }

    @ViewBuilder
    private var detailView: some View {
        switch selection {
        case .overview:
            OverviewView(store: store, navigateTo: { selection = $0 })
        case .queue:
            QueueSchedulerView(store: store)
        case .modules:
            ModulesView(store: store, openScheduler: { selection = .queue })
        case .logs:
            LogsView(store: store)
        case .permissions:
            PermissionsView(store: store)
        }
    }
}
