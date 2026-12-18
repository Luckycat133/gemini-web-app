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
        case .overview: return "square.grid.2x2"
        case .queue: return "slider.horizontal.3"
        case .modules: return "shippingbox"
        case .logs: return "text.alignleft"
        case .permissions: return "lock.shield"
        }
    }
}

struct ContentView: View {
    @Bindable var store: AppStore
    @State private var selection: SidebarDestination = .overview
    @State private var sidebarVisible: Bool = true
    @State private var hoveredNav: SidebarDestination?
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let palette = GeminiPalette(scheme: colorScheme)
        HStack(spacing: 0) {
            if sidebarVisible {
                sidebarView(palette: palette)
                    .frame(width: 256)
                    .background(palette.sidebar)
                    .transition(.move(edge: .leading).combined(with: .opacity))
            }

            VStack(spacing: 0) {
                topBar(palette: palette)

                if let banner = store.lastBanner {
                    toastStrip(
                        icon: "checkmark.circle.fill",
                        tint: palette.positive,
                        message: banner,
                        palette: palette,
                        dismiss: { store.clearBanner() }
                    )
                }
                if let err = store.lastError {
                    toastStrip(
                        icon: "exclamationmark.triangle.fill",
                        tint: palette.warning,
                        message: err,
                        palette: palette,
                        dismiss: { store.clearError() }
                    )
                }

                detailView
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .background(palette.canvas)
        }
        .ignoresSafeArea(.container, edges: .top)
        .background(palette.canvas)
    }

    private func sidebarView(palette: GeminiPalette) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            // Top bar inset aligned with macOS traffic lights
            HStack {
                Spacer()
                Button {
                    withAnimation(.easeInOut(duration: 0.18)) {
                        sidebarVisible.toggle()
                    }
                } label: {
                    Image(systemName: "sidebar.leading")
                        .font(.system(size: 13.5, weight: .medium))
                        .foregroundStyle(palette.textSecondary)
                        .frame(width: 28, height: 28)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .help("Hide Sidebar")
            }
            .padding(.top, 12)
            .padding(.trailing, 14)
            .padding(.bottom, 10)

            // Gemini Studio Brand Mark (mirrors Google Gemini.app top-left)
            HStack(spacing: 10) {
                GeminiSparkleView(size: 22)
                Text("Gemini Studio")
                    .font(.system(size: 18, weight: .semibold, design: .rounded))
                    .foregroundStyle(palette.textPrimary)
            }
            .padding(.horizontal, 18)
            .padding(.bottom, 18)

            // Navigation Pills
            VStack(spacing: 3) {
                ForEach(SidebarDestination.allCases) { item in
                    let isSelected = selection == item
                    let isHovered = hoveredNav == item
                    Button {
                        selection = item
                    } label: {
                        HStack(spacing: 11) {
                            Image(systemName: item.symbol)
                                .font(.system(size: 14, weight: isSelected ? .semibold : .regular))
                                .foregroundStyle(isSelected ? palette.textPrimary : palette.textSecondary)
                                .frame(width: 20)
                            Text(item.title)
                                .font(.system(size: 13.5, weight: isSelected ? .semibold : .regular))
                                .foregroundStyle(isSelected ? palette.textPrimary : palette.textSecondary)
                                .lineLimit(1)
                            Spacer()
                            if item == .queue {
                                let pending = (store.queue?.concurrency.active ?? 0) + (store.queue?.concurrency.queued ?? 0)
                                if pending > 0 {
                                    Text("\(pending)")
                                        .font(.caption2.weight(.semibold))
                                        .monospacedDigit()
                                        .padding(.horizontal, 7)
                                        .padding(.vertical, 2)
                                        .background(palette.blue.opacity(0.18), in: Capsule())
                                        .foregroundStyle(palette.blue)
                                }
                            }
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 9)
                        .background(
                            (isSelected ? palette.pillActive : (isHovered ? palette.surfaceHover.opacity(0.6) : Color.clear)),
                            in: Capsule()
                        )
                        .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .onHover { hovering in
                        hoveredNav = hovering ? item : (hoveredNav == item ? nil : hoveredNav)
                    }
                }
            }
            .padding(.horizontal, 10)

            Spacer()

            if let upd = store.updateStatus, upd.updateAvailable {
                Button {
                    selection = .permissions
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "arrow.down.circle.fill")
                            .foregroundStyle(palette.onBlue)
                        Text("Update Available (\(upd.commitsBehind))")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(palette.onBlue)
                        Spacer()
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(palette.blue, in: Capsule())
                }
                .buttonStyle(.plain)
                .padding(.horizontal, 12)
                .padding(.bottom, 10)
            }

            // Bottom Profile / Gateway Status Footer (mirrors Google Gemini.app bottom-left)
            let isDegraded = store.isGatewayOnline && (store.health?.isDegraded == true)
            let dotColor: Color = !store.isGatewayOnline ? palette.negative : (isDegraded ? palette.warning : palette.positive)
            let tierText = store.quota?.tier?.uppercased()

            VStack(alignment: .leading, spacing: 10) {
                Rectangle()
                    .fill(palette.borderSubtle)
                    .frame(height: 1)

                HStack(spacing: 11) {
                    ZStack {
                        Circle()
                            .fill(palette.surfaceHover)
                            .frame(width: 34, height: 34)
                        GeminiSparkleView(size: 16)
                        Circle()
                            .fill(dotColor)
                            .frame(width: 8, height: 8)
                            .overlay(Circle().stroke(palette.sidebar, lineWidth: 1.5))
                            .offset(x: 11, y: 11)
                    }

                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Text(!store.isGatewayOnline ? "Gateway Offline" : (isDegraded ? "Gateway Degraded" : "Gateway Online"))
                                .font(.system(size: 13, weight: .medium))
                                .foregroundStyle(palette.textPrimary)
                                .lineLimit(1)
                        }
                        HStack(spacing: 5) {
                            if let v = store.health?.version {
                                Text("v\(v)")
                            }
                            if let tier = tierText, !tier.isEmpty {
                                Text("·")
                                Text(tier)
                                    .foregroundStyle(palette.blue)
                            }
                        }
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(palette.textSecondary)
                    }
                    Spacer()
                }
                .padding(.horizontal, 14)

                TimelineView(.periodic(from: .now, by: 5)) { context in
                    Text("Synced \(Formatters.relativeTime(store.lastUpdatedAt, relativeTo: context.date))")
                        .font(.caption2)
                        .foregroundStyle(palette.textTertiary)
                        .padding(.horizontal, 14)
                }
            }
            .padding(.bottom, 14)
        }
    }

    private func topBar(palette: GeminiPalette) -> some View {
        let isDegraded = store.isGatewayOnline && (store.health?.isDegraded == true)
        return HStack(spacing: 12) {
            if !sidebarVisible {
                Button {
                    withAnimation(.easeInOut(duration: 0.18)) {
                        sidebarVisible = true
                    }
                } label: {
                    Image(systemName: "sidebar.leading")
                }
                .buttonStyle(GeminiIconCircleButtonStyle())
                .padding(.leading, 62)
                .help("Show Sidebar")
            }

            Text(selection.title)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(palette.textPrimary)

            Spacer()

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
                    Image(systemName: "key.radiowaves.forward")
                }
            }
            .buttonStyle(GeminiIconCircleButtonStyle())
            .disabled(store.isRefreshingCookies)
            .help("Refresh Chrome browser cookies for Gemini Web")

            Button {
                Task { await store.refreshAll() }
            } label: {
                Image(systemName: "arrow.clockwise")
            }
            .buttonStyle(GeminiIconCircleButtonStyle())
            .help("Refresh status, queue, modules, and logs")
        }
        .padding(.horizontal, 24)
        .padding(.top, 14)
        .padding(.bottom, 12)
        .background(palette.canvas)
    }

    private func toastStrip(
        icon: String,
        tint: Color,
        message: String,
        palette: GeminiPalette,
        dismiss: @escaping () -> Void
    ) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon)
                .foregroundStyle(tint)
            Text(message)
                .font(.callout)
                .foregroundStyle(palette.textPrimary)
                .lineLimit(2)
            Spacer()
            Button("Dismiss", action: dismiss)
                .buttonStyle(.geminiTonalCompact)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(tint.opacity(0.11), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(tint.opacity(0.22), lineWidth: 1)
        )
        .padding(.horizontal, 24)
        .padding(.bottom, 8)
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
