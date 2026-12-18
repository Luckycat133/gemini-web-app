import AppKit
import GeminiWebCoreKit
import SwiftUI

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
        super.init(frame: NSRect(x: 0, y: 0, width: 80, height: 80))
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
        icon.size = NSSize(width: 80, height: 80)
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
        icon.size = NSSize(width: 68, height: 68)
        draggingItem.setDraggingFrame(NSRect(x: 6, y: 6, width: 68, height: 68), contents: icon)

        beginDraggingSession(with: [draggingItem], event: downEvent, source: self)
    }

    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        context == .outsideApplication ? [.copy, .link, .generic] : [.copy]
    }
}

@MainActor
final class PermissionGuideWindowController {
    static let shared = PermissionGuideWindowController()
    private var panel: NSPanel?

    func present(kind: PermissionGuideKind, store: AppStore) {
        let initialStep: PermissionGuideKind = (kind == .fullDiskAccess) ? .fullDiskAccess : .accessibility
        store.openPermissionSettings(for: initialStep)

        panel?.close()

        let contentView = PermissionGuideContentView(
            initialStep: initialStep,
            store: store,
            onDismiss: { [weak self] in
                self?.close()
            }
        )

        let hosting = NSHostingController(rootView: contentView)
        let newPanel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 520, height: 560),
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

        if let screen = NSScreen.main ?? NSScreen.screens.first {
            let vf = screen.visibleFrame
            let x = vf.maxX - 520 - 44
            let y = vf.midY - 280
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
    @State var activeStep: PermissionGuideKind
    @Bindable var store: AppStore
    let onDismiss: () -> Void

    @State private var accessibilityGranted: Bool = false
    @State private var fullDiskAccessGranted: Bool = false
    @State private var migratedHost: Bool = false
    @State private var arrowOffset: CGFloat = -6
    @AppStorage("geminiStudioAppearance") private var appearanceRaw: String = GeminiAppearanceMode.system.rawValue
    @Environment(\.colorScheme) private var systemColorScheme

    init(initialStep: PermissionGuideKind, store: AppStore, onDismiss: @escaping () -> Void) {
        self._activeStep = State(initialValue: initialStep)
        self.store = store
        self.onDismiss = onDismiss
    }

    private var appearanceMode: GeminiAppearanceMode {
        GeminiAppearanceMode(rawValue: appearanceRaw) ?? .system
    }

    private var effectiveScheme: ColorScheme {
        appearanceMode.preferredColorScheme ?? systemColorScheme
    }

    private var isCurrentStepGranted: Bool {
        activeStep == .fullDiskAccess ? fullDiskAccessGranted : accessibilityGranted
    }

    private var allStepsGranted: Bool {
        accessibilityGranted && fullDiskAccessGranted
    }

    var body: some View {
        let palette = GeminiPalette(scheme: effectiveScheme)
        let appURL = store.resolvedAppBundleURL()

        ZStack(alignment: .top) {
            palette.canvas.ignoresSafeArea()
            GeminiAuroraBackdrop()

            VStack(alignment: .leading, spacing: 14) {
                headerSection(palette: palette)
                stepSwitcherPills(palette: palette)
                draggableStageCard(appURL: appURL, palette: palette)
                numberedChecklistCard(palette: palette)
                liveStatusPill(palette: palette)
                bottomActionBar(palette: palette)
            }
            .padding(.horizontal, 20)
            .padding(.top, 24)
            .padding(.bottom, 18)
        }
        .frame(width: 520, height: 560)
        .preferredColorScheme(appearanceMode.preferredColorScheme)
        .onAppear {
            arrowOffset = 6
            accessibilityGranted = store.isPermissionGranted(.accessibility)
            fullDiskAccessGranted = store.isPermissionGranted(.fullDiskAccess)
            migratedHost = store.isApproverUsingStudioHost
        }
        .task {
            while !Task.isCancelled {
                let prevAX = accessibilityGranted
                let prevFDA = fullDiskAccessGranted
                let nextAX = store.isPermissionGranted(.accessibility)
                let nextFDA = store.isPermissionGranted(.fullDiskAccess)

                if nextAX != prevAX || nextFDA != prevFDA {
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) {
                        accessibilityGranted = nextAX
                        fullDiskAccessGranted = nextFDA
                    }
                    if !prevAX && nextAX {
                        await store.migrateApproverToStudioHost()
                        migratedHost = store.isApproverUsingStudioHost
                        if !nextFDA {
                            withAnimation(.easeInOut(duration: 0.25)) {
                                activeStep = .fullDiskAccess
                            }
                            store.openPermissionSettings(for: .fullDiskAccess)
                        }
                    }
                    await store.refreshModulesAndPermissions()
                }
                try? await Task.sleep(for: .milliseconds(500))
            }
        }
    }

    private func headerSection(palette: GeminiPalette) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 10) {
                GeminiSparkleView(size: 20)
                Text("macOS 权限向导")
                    .font(.system(size: 19, weight: .medium))
                    .foregroundStyle(palette.textPrimary)
                Spacer()
                if allStepsGranted {
                    StatusBadge(text: "全部就绪", tone: .positive)
                }
            }
            Text(
                activeStep == .fullDiskAccess
                    ? "允许后台直接读取 Chrome Cookie 完成无感登录态刷新"
                    : "启用后 Studio 原生接管 Gemini.app 自动批准，彻底告别 cua-driver 虚拟鼠标"
            )
            .font(.system(size: 12.5))
            .foregroundStyle(palette.textSecondary)
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func stepSwitcherPills(palette: GeminiPalette) -> some View {
        HStack(spacing: 8) {
            stepPill(
                step: .accessibility,
                title: "1. 辅助功能 (Accessibility)",
                granted: accessibilityGranted,
                palette: palette
            )
            stepPill(
                step: .fullDiskAccess,
                title: "2. 完全磁盘访问 (Full Disk Access)",
                granted: fullDiskAccessGranted,
                palette: palette
            )
        }
    }

    private func stepPill(
        step: PermissionGuideKind,
        title: String,
        granted: Bool,
        palette: GeminiPalette
    ) -> some View {
        let isSelected = activeStep == step
        return Button {
            activeStep = step
        } label: {
            HStack(spacing: 6) {
                Image(systemName: granted ? "checkmark.circle.fill" : (isSelected ? "record.circle" : "circle"))
                    .foregroundStyle(granted ? palette.positive : (isSelected ? palette.blue : palette.textTertiary))
                Text(title)
                    .font(.system(size: 12, weight: isSelected ? .semibold : .medium))
                    .foregroundStyle(palette.textPrimary)
                    .lineLimit(1)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(isSelected ? palette.surfaceElevated : palette.surface.opacity(0.7))
            )
        }
        .buttonStyle(.plain)
    }

    private func draggableStageCard(appURL: URL, palette: GeminiPalette) -> some View {
        VStack(spacing: 12) {
            HStack(spacing: 14) {
                VStack(spacing: 6) {
                    ZStack(alignment: .topTrailing) {
                        RoundedRectangle(cornerRadius: 20, style: .continuous)
                            .strokeBorder(
                                style: StrokeStyle(lineWidth: 1.5, dash: [6, 4])
                            )
                            .foregroundStyle(isCurrentStepGranted ? palette.positive : palette.blue)
                            .frame(width: 96, height: 96)
                            .background(
                                RoundedRectangle(cornerRadius: 20, style: .continuous)
                                    .fill(palette.surfaceElevated)
                            )

                        DraggableAppTile(appURL: appURL)
                            .frame(width: 80, height: 80)

                        Image(systemName: "line.3.horizontal")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(palette.textTertiary)
                            .padding(6)
                    }

                    Text("按住拖动此图标")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(palette.onPrimary)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 3)
                        .background(isCurrentStepGranted ? palette.positive : palette.primaryFill, in: Capsule())
                }

                VStack(spacing: 4) {
                    Image(systemName: "arrow.right")
                        .font(.system(size: 20, weight: .medium))
                        .foregroundStyle(isCurrentStepGranted ? palette.positive : palette.blue)
                        .offset(x: arrowOffset)
                        .animation(
                            .easeInOut(duration: 0.9).repeatForever(autoreverses: true),
                            value: arrowOffset
                        )
                    Text("拖入右侧列表")
                        .font(.system(size: 10.5))
                        .foregroundStyle(palette.textTertiary)
                }
                .frame(width: 78)

                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 6) {
                        Image(systemName: "lock.shield.fill")
                            .font(.system(size: 12))
                            .foregroundStyle(palette.blue)
                        Text(activeStep == .fullDiskAccess ? "完全磁盘访问" : "辅助功能")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(palette.textPrimary)
                    }

                    HStack(spacing: 8) {
                        GeminiSparkleView(size: 16)
                        Text("Gemini Web Studio")
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(palette.textPrimary)
                            .lineLimit(1)
                        Spacer(minLength: 4)
                        Image(systemName: isCurrentStepGranted ? "checkmark.circle.fill" : "circle.dotted")
                            .foregroundStyle(isCurrentStepGranted ? palette.positive : palette.textTertiary)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
                    .background(palette.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))

                    HStack(spacing: 10) {
                        Text("+")
                            .font(.system(size: 13, weight: .bold))
                        Text("−")
                            .font(.system(size: 13, weight: .bold))
                        Spacer()
                        Text("松手即添加")
                            .font(.system(size: 10))
                    }
                    .foregroundStyle(palette.textTertiary)
                }
                .padding(12)
                .frame(maxWidth: .infinity)
                .background(palette.surfaceChip.opacity(0.65), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .fill(palette.surface)
                .shadow(color: palette.cardShadowColor, radius: 12, x: 0, y: 4)
        )
    }

    private func numberedChecklistCard(palette: GeminiPalette) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            checklistRow(num: "1", text: "点击下方「打开系统设置」直接跳到对应隐私列表", palette: palette)
            checklistRow(
                num: "2",
                text: "按住上方 App 图标拖入系统设置列表（如列表里已有 Gemini Web Studio 但未生效，先选中点左下角「-」删除后再重新拖入）",
                palette: palette
            )
            checklistRow(num: "3", text: "完成 Touch ID / 密码验证后，此处 0.5 秒自动变绿（辅助功能生效后自动切换原生托管模式）", palette: palette)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(palette.surface)
        )
    }

    private func checklistRow(num: String, text: String, palette: GeminiPalette) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Text(num)
                .font(.system(size: 11.5, weight: .bold))
                .foregroundStyle(palette.onPrimary)
                .frame(width: 20, height: 20)
                .background(palette.blue, in: Circle())
            Text(text)
                .font(.system(size: 12))
                .foregroundStyle(palette.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func liveStatusPill(palette: GeminiPalette) -> some View {
        let title: String
        let detail: String
        let tone: StatusTone

        if allStepsGranted {
            title = "全部权限已就绪 — 原生模式已永久固定"
            detail = migratedHost || store.isApproverUsingStudioHost
                ? "辅助功能与完全磁盘访问均已生效，后台 Approver 已切换为原生托管模式（无需 cua-driver）。"
                : "辅助功能与完全磁盘访问均已生效。"
            tone = .positive
        } else if isCurrentStepGranted {
            title = activeStep == .accessibility
                ? "辅助功能已生效 — 已自动切换原生托管模式"
                : "完全磁盘访问已生效"
            detail = activeStep == .accessibility
                ? "后台 Approver 正在接管原生自动批准；可继续切换到步骤 2 完成完全磁盘访问。"
                : "Chrome Cookie 无感刷新已就绪。"
            tone = .positive
        } else {
            title = "等待系统设置批准（每 0.5s 自动检测）…"
            detail = "当前检查：\(activeStep == .fullDiskAccess ? "完全磁盘访问" : "辅助功能") · 如已开启仍未变绿，可先移除旧条目再拖入。"
            tone = .accent
        }

        return GeminiStatusRow(title: title, detail: detail, tone: tone)
    }

    private func bottomActionBar(palette: GeminiPalette) -> some View {
        HStack(spacing: 10) {
            if !isCurrentStepGranted {
                Button {
                    store.openPermissionSettings(for: activeStep)
                } label: {
                    Label("打开系统设置", systemImage: "gearshape")
                }
                .buttonStyle(.geminiPrimaryCompact)
            } else {
                Button {
                    store.openPermissionSettings(for: activeStep)
                } label: {
                    Label("打开系统设置", systemImage: "gearshape")
                }
                .buttonStyle(.geminiTonalCompact)
            }

            Button {
                store.revealAppInFinder()
            } label: {
                Label("在 Finder 显示", systemImage: "folder")
            }
            .buttonStyle(.geminiGhost)

            Spacer()

            Button("完成 / 关闭") {
                onDismiss()
            }
            .buttonStyle(allStepsGranted ? .geminiPrimary : .geminiTonal)
        }
    }
}
