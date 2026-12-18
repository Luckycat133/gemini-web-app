import AppKit
import GeminiWebCoreKit
import SwiftUI

/// Native AppKit draggable app tile exporting the real `.app` bundle `NSURL` via `NSDraggingSource`,
/// matching how Codex / ChatGPT / DSH let users drag the app directly into macOS System Settings lists.
struct DraggableAppTile: NSViewRepresentable {
    let appURL: URL

    func makeNSView(context: Context) -> DraggableAppNSView {
        DraggableAppNSView(appURL: appURL)
    }

    func updateNSView(_ nsView: DraggableAppNSView, context: Context) {
        nsView.appURL = appURL
        nsView.refreshIcon()
    }
}

final class DraggableAppNSView: NSView, NSDraggingSource {
    var appURL: URL
    private let imageView = NSImageView()
    private var mouseDownEvent: NSEvent?

    init(appURL: URL) {
        self.appURL = appURL
        super.init(frame: NSRect(x: 0, y: 0, width: 72, height: 72))
        wantsLayer = true
        imageView.imageScaling = .scaleProportionallyUpOrDown
        imageView.frame = bounds
        imageView.autoresizingMask = [.width, .height]
        addSubview(imageView)
        refreshIcon()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func refreshIcon() {
        let icon = NSWorkspace.shared.icon(forFile: appURL.path)
        icon.size = NSSize(width: 72, height: 72)
        imageView.image = icon
    }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .openHand)
    }

    override func mouseDown(with event: NSEvent) {
        mouseDownEvent = event
    }

    override func mouseDragged(with event: NSEvent) {
        guard let downEvent = mouseDownEvent else { return }
        let start = convert(downEvent.locationInWindow, from: nil)
        let current = convert(event.locationInWindow, from: nil)
        guard hypot(current.x - start.x, current.y - start.y) >= 3 else { return }
        mouseDownEvent = nil

        let draggingItem = NSDraggingItem(pasteboardWriter: appURL as NSURL)
        let icon = NSWorkspace.shared.icon(forFile: appURL.path)
        icon.size = NSSize(width: 64, height: 64)
        draggingItem.setDraggingFrame(NSRect(x: 4, y: 4, width: 64, height: 64), contents: icon)

        beginDraggingSession(with: [draggingItem], event: downEvent, source: self)
    }

    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        context == .outsideApplication ? [.copy, .link, .generic] : [.copy]
    }
}

/// Manages a single always-on-top floating NSPanel that stays visible alongside macOS System Settings
/// while the user drags Gemini Web Studio.app into Accessibility or Full Disk Access.
@MainActor
final class PermissionGuideWindowController {
    static let shared = PermissionGuideWindowController()
    private var panel: NSPanel?

    func present(kind: PermissionGuideKind, store: AppStore) {
        // 1. Trigger native macOS TCC registration & open the exact System Settings pane first
        store.openPermissionSettings(for: kind)

        // 2. Close any existing guide panel
        panel?.close()

        let contentView = PermissionGuideContentView(
            kind: kind,
            store: store,
            onDismiss: { [weak self] in
                self?.close()
            }
        )

        let hosting = NSHostingController(rootView: contentView)
        let newPanel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 452, height: 452),
            styleMask: [.titled, .closable, .fullSizeContentView, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        newPanel.titleVisibility = .hidden
        newPanel.titlebarAppearsTransparent = true
        newPanel.isMovableByWindowBackground = true
        newPanel.level = .floating
        newPanel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        newPanel.isReleasedWhenClosed = false
        newPanel.contentViewController = hosting

        // Position neatly on the right half of the active screen so System Settings sits unobstructed beside it
        if let screen = NSScreen.main ?? NSScreen.screens.first {
            let vf = screen.visibleFrame
            let x = vf.maxX - 452 - 48
            let y = vf.midY - 226
            newPanel.setFrameOrigin(NSPoint(x: max(vf.minX + 24, x), y: max(vf.minY + 24, y)))
        } else {
            newPanel.center()
        }

        newPanel.orderFrontRegardless()
        self.panel = newPanel
    }

    func close() {
        panel?.close()
        panel = nil
    }
}

private struct PermissionGuideContentView: View {
    let kind: PermissionGuideKind
    @Bindable var store: AppStore
    let onDismiss: () -> Void

    @State private var isGranted: Bool = false
    @State private var arrowOffset: CGFloat = -6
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
        let appURL = store.resolvedAppBundleURL()

        ZStack(alignment: .top) {
            palette.canvas.ignoresSafeArea()
            GeminiAuroraBackdrop()

            VStack(alignment: .leading, spacing: 18) {
                // Header
                HStack(spacing: 10) {
                    GeminiSparkleView(size: 20)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(kind.title)
                            .font(.system(size: 18, weight: .light))
                            .foregroundStyle(palette.textPrimary)
                        Text(kind.settingsPaneTitle)
                            .font(.system(size: 12))
                            .foregroundStyle(palette.textSecondary)
                    }
                    Spacer()
                }
                .padding(.top, 10)

                // Interactive Drag Stage Card (28px borderless surface)
                VStack(spacing: 14) {
                    HStack(spacing: 18) {
                        // Real Draggable App Icon
                        VStack(spacing: 6) {
                            DraggableAppTile(appURL: appURL)
                                .frame(width: 72, height: 72)
                                .shadow(color: palette.pillShadowColor, radius: 10, x: 0, y: 4)
                            Text("Drag me")
                                .font(.system(size: 11.5, weight: .medium))
                                .foregroundStyle(palette.onPrimary)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 3)
                                .background(palette.primaryFill, in: Capsule())
                        }

                        // Animated drag arrow
                        VStack(spacing: 4) {
                            Image(systemName: "arrow.right")
                                .font(.system(size: 20, weight: .light))
                                .foregroundStyle(palette.blue)
                                .offset(x: arrowOffset)
                                .animation(
                                    .easeInOut(duration: 1.0).repeatForever(autoreverses: true),
                                    value: arrowOffset
                                )
                            Text("Drop into list")
                                .font(.system(size: 10.5))
                                .foregroundStyle(palette.textTertiary)
                        }
                        .frame(width: 78)

                        // System Settings destination illustration
                        VStack(alignment: .leading, spacing: 8) {
                            HStack(spacing: 6) {
                                Image(systemName: "gearshape.fill")
                                    .font(.system(size: 12))
                                    .foregroundStyle(palette.textSecondary)
                                Text("System Settings")
                                    .font(.system(size: 11.5, weight: .medium))
                                    .foregroundStyle(palette.textPrimary)
                            }
                            HStack(spacing: 8) {
                                GeminiSparkleView(size: 14)
                                Text("Gemini Studio")
                                    .font(.system(size: 11))
                                    .foregroundStyle(palette.textPrimary)
                                    .lineLimit(1)
                                Spacer(minLength: 4)
                                Capsule()
                                    .fill(isGranted ? palette.positive : palette.blue)
                                    .frame(width: 24, height: 14)
                                    .overlay(
                                        Circle()
                                            .fill(Color.white)
                                            .frame(width: 10, height: 10)
                                            .offset(x: 5)
                                    )
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 6)
                            .background(palette.surfaceElevated, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        }
                        .padding(12)
                        .frame(maxWidth: .infinity)
                        .background(palette.surfaceChip.opacity(0.65), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                    }

                    Text(kind.instructionText)
                        .font(.system(size: 12.5))
                        .foregroundStyle(palette.textSecondary)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(18)
                .frame(maxWidth: .infinity)
                .background(
                    RoundedRectangle(cornerRadius: 24, style: .continuous)
                        .fill(palette.surface)
                        .shadow(color: palette.cardShadowColor, radius: 14, x: 0, y: 4)
                )

                // Live approval status row
                GeminiStatusRow(
                    title: isGranted ? "Approved — Permission Active" : "Waiting for macOS Approval…",
                    detail: isGranted
                        ? "Gemini Web Studio now has permission. Future hot updates will preserve this grant automatically."
                        : "Drop the icon into System Settings or toggle Gemini Web Studio ON. This window detects approval automatically.",
                    tone: isGranted ? .positive : .accent
                )

                // Bottom quick actions
                HStack(spacing: 10) {
                    Button {
                        store.openPermissionSettings(for: kind)
                    } label: {
                        Label("Open Settings", systemImage: "gearshape")
                    }
                    .buttonStyle(.geminiTonalCompact)

                    Button {
                        store.revealAppInFinder()
                    } label: {
                        Label("Reveal App", systemImage: "folder")
                    }
                    .buttonStyle(.geminiGhost)

                    Spacer()

                    Button(isGranted ? "Done" : "Close") {
                        onDismiss()
                    }
                    .buttonStyle(isGranted ? .geminiPrimary : .geminiTonal)
                }
            }
            .padding(.horizontal, 22)
            .padding(.top, 26)
            .padding(.bottom, 22)
        }
        .frame(width: 452, height: 452)
        .preferredColorScheme(appearanceMode.preferredColorScheme)
        .onAppear {
            arrowOffset = 6
            isGranted = store.isPermissionGranted(kind)
        }
        .task {
            while !Task.isCancelled {
                let granted = store.isPermissionGranted(kind)
                if granted != isGranted {
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) {
                        isGranted = granted
                    }
                    await store.refreshModulesAndPermissions()
                    if granted {
                        try? await Task.sleep(for: .seconds(1.8))
                        onDismiss()
                        return
                    }
                }
                try? await Task.sleep(for: .milliseconds(800))
            }
        }
    }
}
