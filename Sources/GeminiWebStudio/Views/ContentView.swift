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
        case .queue: return "Scheduler"
        case .modules: return "Modules"
        case .logs: return "Logs & Requests"
        case .permissions: return "Updates & Auth"
        }
    }

    var symbol: String {
        switch self {
        case .overview: return "sparkles.rectangle.stack"
        case .queue: return "slider.horizontal.3"
        case .modules: return "shippingbox"
        case .logs: return "text.alignleft"
        case .permissions: return "checkmark.shield"
        }
    }
}

struct ContentView: View {
    @Bindable var store: AppStore
    @State private var selection: SidebarDestination = .overview
    @State private var sidebarVisible: Bool = true
    @State private var hoveredNav: SidebarDestination?
    @AppStorage("geminiStudioAppearance") private var appearanceRaw: String = GeminiAppearanceMode.system.rawValue
    @Environment(\.colorScheme) private var systemColorScheme

    private var appearanceMode: GeminiAppearanceMode {
        GeminiAppearanceMode(rawValue: appearanceRaw) ?? .system
    }

    private var effectiveScheme: ColorScheme {
        appearanceMode.preferredColorScheme ?? systemColorScheme
    }

    var body: some View {
        let palette = GeminiPalette(scheme: effectiveScheme)
        HStack(spacing: 0) {
            if sidebarVisible {
                sidebarView(palette: palette)
                    .frame(width: 248)
                    .background(palette.sidebar)
                    .transition(.move(edge: .leading).combined(with: .opacity))
            }

            ZStack(alignment: .top) {
                palette.canvas.ignoresSafeArea()
                GeminiAuroraBackdrop()

                VStack(spacing: 0) {
                    topBar(palette: palette)

                    if let banner = store.lastBanner {
                        toastStrip(
                            tone: .positive,
                            message: banner,
                            palette: palette,
                            dismiss: { store.clearBanner() }
                        )
                    }
                    if let err = store.lastError {
                        toastStrip(
                            tone: .warning,
                            message: err,
                            palette: palette,
                            dismiss: { store.clearError() }
                        )
                    }

                    detailView
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
        }
        .ignoresSafeArea(.container, edges: .top)
        .preferredColorScheme(appearanceMode.preferredColorScheme)
    }

    private func sidebarView(palette: GeminiPalette) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            // Top bar inset aligned with macOS traffic lights
            HStack {
                Spacer()
                Button {
                    withAnimation(.spring(response: 0.32, dampingFraction: 0.84)) {
                        sidebarVisible.toggle()
                    }
                } label: {
                    Image(systemName: "sidebar.leading")
                        .font(.system(size: 14, weight: .regular))
                        .foregroundStyle(palette.textTertiary)
                        .frame(width: 32, height: 32)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .help("Hide Sidebar")
            }
            .padding(.top, 12)
            .padding(.trailing, 14)
            .padding(.bottom, 14)

            // Google Gemini wordmark lockup
            HStack(spacing: 10) {
                GeminiSparkleView(size: 22)
                Text("Gemini Studio")
                    .font(.system(size: 18, weight: .regular))
                    .foregroundStyle(palette.textPrimary)
            }
            .padding(.horizontal, 18)
            .padding(.bottom, 22)

            // Full-pill navigation rows (DESIGN.md: zero border, chip grey active + medium weight)
            VStack(spacing: 4) {
                ForEach(SidebarDestination.allCases) { item in
                    let isSelected = selection == item
                    let isHovered = hoveredNav == item
                    Button {
                        withAnimation(.spring(response: 0.28, dampingFraction: 0.86)) {
                            selection = item
                        }
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: item.symbol)
                                .font(.system(size: 14, weight: isSelected ? .medium : .regular))
                                .foregroundStyle(isSelected ? palette.textStrong : palette.textSecondary)
                                .frame(width: 20)
                            Text(item.title)
                                .font(.system(size: 13.5, weight: isSelected ? .medium : .regular))
                                .foregroundStyle(isSelected ? palette.textStrong : palette.textPrimary)
                                .lineLimit(1)
                            Spacer()
                            if item == .queue {
                                let pending = (store.queue?.concurrency.active ?? 0) + (store.queue?.concurrency.queued ?? 0)
                                if pending > 0 {
                                    Text("\(pending)")
                                        .font(.system(size: 11, weight: .medium))
                                        .monospacedDigit()
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 2)
                                        .background(palette.primaryFill, in: Capsule())
                                        .foregroundStyle(palette.onPrimary)
                                }
                            } else if item == .permissions, store.updateStatus?.updateAvailable == true {
                                Circle()
                                    .fill(palette.blue)
                                    .frame(width: 7, height: 7)
                            }
                        }
                        .padding(.horizontal, 14)
                        .frame(height: 36)
                        .background(
                            (isSelected ? palette.pillActive : (isHovered ? palette.surfaceChip.opacity(0.6) : Color.clear)),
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

            // Hot-Update Available Callout Pill
            if let upd = store.updateStatus, upd.updateAvailable {
                Button {
                    withAnimation(.spring(response: 0.28, dampingFraction: 0.86)) {
                        selection = .permissions
                    }
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "arrow.down.circle.fill")
                            .font(.system(size: 13.5))
                        Text(upd.latestTag.map { "Update \($0)" } ?? "Update Available")
                            .font(.system(size: 13, weight: .medium))
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.system(size: 11, weight: .medium))
                    }
                    .foregroundStyle(palette.onPrimary)
                    .padding(.horizontal, 14)
                    .frame(height: 36)
                    .background(palette.primaryFill, in: Capsule())
                }
                .buttonStyle(.plain)
                .padding(.horizontal, 12)
                .padding(.bottom, 12)
            }

            // Appearance switcher pill (Auto / Light / Dark)
            HStack(spacing: 2) {
                ForEach(GeminiAppearanceMode.allCases) { mode in
                    let active = appearanceMode == mode
                    Button {
                        withAnimation(.spring(response: 0.26, dampingFraction: 0.85)) {
                            appearanceRaw = mode.rawValue
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: mode.symbol)
                                .font(.system(size: 11, weight: active ? .medium : .regular))
                            Text(mode.rawValue)
                                .font(.system(size: 11.5, weight: active ? .medium : .regular))
                        }
                        .foregroundStyle(active ? palette.textStrong : palette.textSecondary)
                        .frame(maxWidth: .infinity)
                        .frame(height: 28)
                        .background(active ? palette.surface : Color.clear, in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(3)
            .background(palette.surfaceChip, in: Capsule())
            .padding(.horizontal, 12)
            .padding(.bottom, 14)

            // Borderless Gateway Status Footer
            let isDegraded = store.isGatewayOnline && (store.health?.isDegraded == true)
            let dotColor: Color = !store.isGatewayOnline ? palette.negative : (isDegraded ? palette.warning : palette.positive)
            let tierText = store.quota?.tier?.uppercased()

            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 11) {
                    ZStack {
                        Circle()
                            .fill(palette.surfaceChip)
                            .frame(width: 34, height: 34)
                        GeminiSparkleView(size: 16)
                        Circle()
                            .fill(dotColor)
                            .frame(width: 8, height: 8)
                            .overlay(Circle().stroke(palette.sidebar, lineWidth: 1.5))
                            .offset(x: 11, y: 11)
                    }

                    VStack(alignment: .leading, spacing: 2) {
                        Text(!store.isGatewayOnline ? "Gateway Offline" : (isDegraded ? "Gateway Degraded" : "Gateway Online"))
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(palette.textPrimary)
                            .lineLimit(1)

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
                        .font(.system(size: 11.5, weight: .regular))
                        .foregroundStyle(palette.textSecondary)
                    }
                    Spacer()
                }

                TimelineView(.periodic(from: .now, by: 5)) { context in
                    Text("Synced \(Formatters.relativeTime(store.lastUpdatedAt, relativeTo: context.date))")
                        .font(.system(size: 11))
                        .foregroundStyle(palette.textTertiary)
                        .padding(.leading, 45)
                }
            }
            .padding(.horizontal, 14)
            .padding(.bottom, 16)
        }
    }

    private func topBar(palette: GeminiPalette) -> some View {
        let isDegraded = store.isGatewayOnline && (store.health?.isDegraded == true)
        return HStack(spacing: 10) {
            if !sidebarVisible {
                Button {
                    withAnimation(.spring(response: 0.32, dampingFraction: 0.84)) {
                        sidebarVisible = true
                    }
                } label: {
                    Image(systemName: "sidebar.leading")
                }
                .buttonStyle(GeminiIconCircleButtonStyle())
                .padding(.leading, 56)
                .help("Show Sidebar")
            }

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
            .help("Refresh Browser Cookies")

            Button {
                Task { await store.refreshAll() }
            } label: {
                Image(systemName: "arrow.clockwise")
            }
            .buttonStyle(GeminiIconCircleButtonStyle())
            .help("Refresh Now")
        }
        .padding(.horizontal, 28)
        .padding(.top, 14)
        .padding(.bottom, 8)
    }

    private func toastStrip(
        tone: StatusTone,
        message: String,
        palette: GeminiPalette,
        dismiss: @escaping () -> Void
    ) -> some View {
        let accent = tone.color(in: palette)
        return HStack(spacing: 10) {
            Circle()
                .fill(accent)
                .frame(width: 7, height: 7)
            Text(message)
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(palette.textPrimary)
                .lineLimit(2)
            Spacer()
            Button(action: dismiss) {
                Image(systemName: "xmark")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(palette.textTertiary)
                    .frame(width: 22, height: 22)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(palette.surface, in: Capsule())
        .shadow(color: palette.cardShadowColor, radius: 10, x: 0, y: 3)
        .padding(.horizontal, 28)
        .padding(.bottom, 10)
    }

    @ViewBuilder
    private var detailView: some View {
        switch selection {
        case .overview:
            OverviewView(store: store, navigateTo: { dest in
                withAnimation(.spring(response: 0.28, dampingFraction: 0.86)) {
                    selection = dest
                }
            })
        case .queue:
            QueueSchedulerView(store: store)
        case .modules:
            ModulesView(store: store, openScheduler: {
                withAnimation(.spring(response: 0.28, dampingFraction: 0.86)) {
                    selection = .queue
                }
            })
        case .logs:
            LogsView(store: store)
        case .permissions:
            PermissionsView(store: store)
        }
    }
}
