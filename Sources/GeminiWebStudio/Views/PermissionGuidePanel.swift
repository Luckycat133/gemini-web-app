import AppKit
import CoreGraphics
import GeminiWebCoreKit
import SwiftUI

/// Codex / DSH-style docked translucent permission drag bar that automatically anchors onto
/// the bottom margin of macOS System Settings, hides itself the instant dragging begins so it
/// never obstructs the drop list, and auto-migrates the background approver upon approval.
@MainActor
final class PermissionGuideWindowController: NSObject, NSWindowDelegate {
    static let shared = PermissionGuideWindowController()

    private var panel: DockedGuidePanel?
    private var timer: Timer?
    private var approvalTask: Task<Void, Never>?
    var kind: PermissionGuideKind = .accessibility
    weak var store: AppStore?
    private var returnApplication: NSRunningApplication?
    var instructionLabel: NSTextField?
    private var failureLabel: NSTextField?
    private var arrowView: NSImageView?
    var appTile: DockedDraggableAppRow?
    private var workspaceObserver: NSObjectProtocol?
    private var settingsWindowID: CGWindowID?
    private var dragging = false
    private var droppedWaitingGrant = false
    private var dropStartedAt: Date?
    private var presentedAt: Date?
    var activeLang: ResolvedStudioLanguage = AppLanguageMode.system.resolved()

    var currentPanelTitle: String? { panel?.title }

    func present(kind: PermissionGuideKind, store: AppStore) {
        let langMode = AppLanguageMode(rawValue: UserDefaults.standard.string(forKey: "geminiStudioLanguage") ?? "") ?? .system
        let lang = langMode.resolved()
        let previousApp = NSWorkspace.shared.frontmostApplication

        dismiss(activatePrevious: false)

        self.kind = kind
        self.store = store
        self.activeLang = lang
        self.returnApplication = previousApp?.bundleIdentifier == "com.apple.systempreferences" ? nil : previousApp
        self.settingsWindowID = nil
        self.dragging = false
        self.droppedWaitingGrant = false
        self.dropStartedAt = nil
        self.presentedAt = Date()

        // Open the exact macOS System Settings pane cleanly (no blocking Apple modal alert).
        store.openPermissionSettings(for: kind)

        let appURL = store.resolvedAppBundleURL()
        let appName = appURL.lastPathComponent

        let newPanel = DockedGuidePanel(
            contentRect: NSRect(x: 0, y: 0, width: 320, height: 156),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        newPanel.delegate = self
        newPanel.title = appName
        newPanel.isReleasedWhenClosed = false
        newPanel.isOpaque = false
        newPanel.backgroundColor = .clear
        newPanel.hasShadow = true
        newPanel.level = .floating
        newPanel.isFloatingPanel = true
        newPanel.hidesOnDeactivate = false
        newPanel.becomesKeyOnlyIfNeeded = true
        newPanel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        newPanel.onDismiss = { [weak self] in
            self?.dismiss(activatePrevious: true)
        }

        let surface = NSVisualEffectView()
        surface.material = .popover
        surface.blendingMode = .behindWindow
        surface.state = .active
        surface.wantsLayer = true
        surface.layer?.cornerRadius = 18
        surface.layer?.borderWidth = 0.5
        surface.layer?.borderColor = NSColor.separatorColor.cgColor
        surface.layer?.masksToBounds = true
        surface.maskImage = Self.roundedMask(radius: 18)
        newPanel.contentView = surface

        let arrow = NSImageView()
        arrow.image = NSImage(systemSymbolName: "arrow.up", accessibilityDescription: nil)?
            .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: 24, weight: .semibold))
        arrow.contentTintColor = .systemBlue
        arrow.translatesAutoresizingMaskIntoConstraints = false

        let instruction = NSTextField(wrappingLabelWithString: Self.instructionText(for: kind, appName: appName, lang: lang))
        instruction.font = .systemFont(ofSize: 13.5, weight: .regular)
        instruction.textColor = .secondaryLabelColor
        instruction.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        let headingInset = NSView()
        headingInset.translatesAutoresizingMaskIntoConstraints = false
        let heading = NSStackView(views: [headingInset, arrow, instruction])
        heading.orientation = .horizontal
        heading.alignment = .centerY
        heading.spacing = 10

        let backLabel = lang.text(zh: "返回 Gemini Web Studio", en: "Back to Gemini Web Studio")
        let backButton = NSButton(
            image: NSImage(systemSymbolName: "chevron.left", accessibilityDescription: backLabel) ?? NSImage(),
            target: self,
            action: #selector(goBack)
        )
        backButton.bezelStyle = .circular
        backButton.toolTip = backLabel
        backButton.setAccessibilityLabel(backLabel)
        backButton.translatesAutoresizingMaskIntoConstraints = false

        let finderLabel = lang.text(zh: "在访达中显示", en: "Show in Finder")
        let dragHint = lang.text(zh: "向上拖入列表", en: "Drag up into list")
        let appTile = DockedDraggableAppRow(
            appURL: appURL,
            finderLabel: finderLabel,
            dragHint: dragHint,
            dragBegan: { [weak self, weak newPanel] in
                guard let self, let newPanel, self.panel === newPanel else { return }
                self.dragging = true
                // Fade out & pass mouse through WITHOUT calling orderOut (orderOut destroys the
                // active NSDraggingSource host window on macOS and aborts/glitches the drop!).
                newPanel.ignoresMouseEvents = true
                newPanel.animator().alphaValue = 0.22
            },
            dragEnded: { [weak self, weak newPanel] operation in
                guard let self, let newPanel, self.panel === newPanel else { return }
                self.dragging = false
                newPanel.ignoresMouseEvents = false
                if operation.isEmpty {
                    self.droppedWaitingGrant = false
                    newPanel.animator().alphaValue = 1.0
                    self.update()
                } else {
                    self.droppedWaitingGrant = true
                    self.dropStartedAt = Date()
                    newPanel.animator().alphaValue = 0.65
                }
            },
            reportFailure: { [weak self] in
                guard let self else { return }
                self.showFailure(
                    self.activeLang.text(
                        zh: "找不到 Gemini Web Studio.app，请确认已安装到 ~/Applications。",
                        en: "Gemini Web Studio.app could not be located. Ensure it is installed in ~/Applications."
                    )
                )
            }
        )
        newPanel.initialFirstResponder = appTile

        let row = NSStackView(views: [backButton, appTile])
        row.orientation = .horizontal
        row.alignment = .centerY
        row.spacing = 12

        let failure = NSTextField(wrappingLabelWithString: "")
        failure.font = .systemFont(ofSize: 12)
        failure.textColor = .systemRed
        failure.isHidden = true

        let content = NSStackView(views: [heading, row, failure])
        content.orientation = .vertical
        content.alignment = .leading
        content.spacing = 10
        content.translatesAutoresizingMaskIntoConstraints = false
        surface.addSubview(content)

        NSLayoutConstraint.activate([
            content.leadingAnchor.constraint(equalTo: surface.leadingAnchor, constant: 16),
            content.trailingAnchor.constraint(equalTo: surface.trailingAnchor, constant: -16),
            content.topAnchor.constraint(equalTo: surface.topAnchor, constant: 14),
            content.bottomAnchor.constraint(lessThanOrEqualTo: surface.bottomAnchor, constant: -14),
            heading.widthAnchor.constraint(equalTo: content.widthAnchor),
            row.widthAnchor.constraint(equalTo: content.widthAnchor),
            failure.widthAnchor.constraint(equalTo: content.widthAnchor),
            headingInset.widthAnchor.constraint(equalToConstant: 42),
            arrow.widthAnchor.constraint(equalToConstant: 26),
            arrow.heightAnchor.constraint(equalToConstant: 28),
            backButton.widthAnchor.constraint(equalToConstant: 30),
            backButton.heightAnchor.constraint(equalToConstant: 30),
            appTile.heightAnchor.constraint(equalToConstant: 44),
        ])

        self.panel = newPanel
        self.instructionLabel = instruction
        self.failureLabel = failure
        self.arrowView = arrow
        self.appTile = appTile

        update()

        workspaceObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.update()
            }
        }

        let pollTimer = Timer(timeInterval: 0.16, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.update()
            }
        }
        self.timer = pollTimer
        RunLoop.main.add(pollTimer, forMode: .common)
    }

    func close() {
        dismiss(activatePrevious: false)
    }

    func windowWillClose(_ notification: Notification) {
        guard let window = notification.object as? NSWindow, window === panel else { return }
        dismiss(activatePrevious: false)
    }

    @objc private func goBack() {
        dismiss(activatePrevious: true)
    }

    private func dismiss(activatePrevious: Bool, cancelApprovalTask: Bool = true) {
        timer?.invalidate()
        timer = nil
        if let workspaceObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(workspaceObserver)
            self.workspaceObserver = nil
        }
        if cancelApprovalTask {
            approvalTask?.cancel()
            approvalTask = nil
        }
        let previous = returnApplication
        returnApplication = nil
        let window = panel
        panel = nil
        instructionLabel = nil
        failureLabel = nil
        arrowView = nil
        appTile = nil
        settingsWindowID = nil
        dragging = false
        droppedWaitingGrant = false
        dropStartedAt = nil
        presentedAt = nil
        window?.close()
        if activatePrevious, let previous, !previous.isTerminated {
            _ = previous.activate(options: [])
        }
    }

    private func showFailure(_ message: String) {
        failureLabel?.stringValue = message
        failureLabel?.isHidden = false
        updatePosition()
    }

    private func update() {
        guard panel != nil, !dragging else { return }

        if let store, store.isPermissionGranted(kind) {
            let approvedKind = kind
            let lang = activeLang
            approvalTask?.cancel()
            dismiss(activatePrevious: true, cancelApprovalTask: false)
            approvalTask = Task { @MainActor [weak self] in
                await store.refreshModulesAndPermissions()
                guard !Task.isCancelled else { return }
                if approvedKind == .accessibility {
                    await store.migrateApproverToStudioHost()
                    guard !Task.isCancelled else { return }
                    store.lastBanner = lang.text(
                        zh: "辅助功能已批准 — 后台自动批准已自动切换为 Studio 原生托管模式（不再依赖 cua-driver）。",
                        en: "Accessibility granted — auto-approver switched to Native Studio Host (no cua-driver needed)."
                    )
                } else {
                    store.lastBanner = lang.text(
                        zh: "完全磁盘访问已批准 — 后台 Chrome Cookie 刷新已就绪。",
                        en: "Full Disk Access granted — background Chrome cookie refresh is ready."
                    )
                }
                self?.approvalTask = nil
            }
            return
        }

        // If user dropped the icon and macOS is prompting for Touch ID / password, stay hidden up to 12s
        // before gently reappearing in case the user cancelled authentication.
        if droppedWaitingGrant {
            if let started = dropStartedAt, Date().timeIntervalSince(started) < 12.0 {
                return
            }
            droppedWaitingGrant = false
        }

        updatePosition()
    }

    private func updatePosition() {
        guard let panel, !dragging, let primary = NSScreen.screens.first else { return }
        let targets = Self.settingsWindows(primaryHeight: primary.frame.height)
        let placementTargets = targets.map { PermissionGuideWindow(id: $0.id, frame: $0.frame) }
        let target = PermissionGuidePlacement.target(in: placementTargets, pinned: settingsWindowID)
        if let target {
            settingsWindowID = target.id
            let targetTitle = targets.first(where: { $0.id == target.id })?.title
            applyGuideStage(windowTitle: targetTitle)
        } else if settingsWindowID != nil {
            dismiss(activatePrevious: false)
            return
        } else if let presentedAt, Date().timeIntervalSince(presentedAt) < 2.5 {
            return
        }

        let settings = target?.frame
        let hasAuthSheet = Self.hasAuthenticationSheet()
        let frontBundle = NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? ""
        let ownBundle = Bundle.main.bundleIdentifier ?? ""
        let inLaunchGrace = presentedAt.map { Date().timeIntervalSince($0) < 2.5 } ?? false
        let settingsContextActive = hasAuthSheet
            || inLaunchGrace
            || frontBundle == "com.apple.systempreferences"
            || (!ownBundle.isEmpty && frontBundle == ownBundle)
            || frontBundle == "com.apple.SecurityAgent"
            || frontBundle == "com.apple.LocalAuthentication.UIAgent"
            || frontBundle == "com.apple.CoreServicesUIAgent"

        guard settingsContextActive else {
            if panel.isVisible {
                panel.orderOut(nil)
            }
            return
        }

        let screen = NSScreen.screens.max { left, right in
            let ref = settings ?? primary.frame
            let a = left.frame.intersection(ref)
            let b = right.frame.intersection(ref)
            return (a.isNull ? 0 : a.width * a.height) < (b.isNull ? 0 : b.width * b.height)
        } ?? primary

        let preferredWidth: CGFloat = 324
        let width = min(preferredWidth, screen.visibleFrame.width - 24)
        instructionLabel?.preferredMaxLayoutWidth = width - 110
        failureLabel?.preferredMaxLayoutWidth = width - 32
        let headingHeight = max(36, instructionLabel?.fittingSize.height ?? 36)
        let failureHeight = failureLabel?.isHidden == false ? 10 + (failureLabel?.fittingSize.height ?? 0) : 0
        let height = max(136, ceil(headingHeight + 10 + 44 + 28 + failureHeight))
        let placed = PermissionGuidePlacement.sideDockedFrame(
            settings: settings,
            visible: screen.visibleFrame,
            size: CGSize(width: width, height: height)
        )
        let frame = placed.frame

        let arrowSymbol: String
        switch placed.dockSide {
        case "right": arrowSymbol = "arrow.left"
        case "left": arrowSymbol = "arrow.right"
        default: arrowSymbol = "arrow.up"
        }
        arrowView?.image = NSImage(systemSymbolName: arrowSymbol, accessibilityDescription: nil)?
            .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: 22, weight: .semibold))

        // Yield below Touch ID / SecurityAgent auth dialogs while staying reliably above System Settings.
        let desiredLevel: NSWindow.Level = hasAuthSheet ? .normal : .floating
        if panel.level != desiredLevel {
            panel.level = desiredLevel
        }

        if panel.frame != frame {
            panel.setFrame(frame, display: true)
            panel.invalidateShadow()
        }

        if !panel.isVisible {
            panel.alphaValue = droppedWaitingGrant ? 0.65 : 1.0
            panel.orderFrontRegardless()
        } else if !droppedWaitingGrant && panel.alphaValue < 0.99 {
            panel.alphaValue = 1.0
        }
    }
}
