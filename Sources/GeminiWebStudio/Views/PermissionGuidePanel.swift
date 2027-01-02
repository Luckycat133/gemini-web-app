import AppKit
import ApplicationServices
import CoreGraphics
import GeminiWebCoreKit
import SwiftUI

@MainActor
final class PermissionGuideWindowController: NSObject, NSWindowDelegate {
    static let shared = PermissionGuideWindowController()

    var panel: DockedGuidePanel?
    private var timer: Timer?
    private var approvalTask: Task<Void, Never>?
    var kind: PermissionGuideKind = .accessibility
    weak var store: AppStore?
    private var returnApplication: NSRunningApplication?
    var instructionLabel: NSTextField?
    var failureLabel: NSTextField?
    var arrowView: NSImageView?
    var appTile: DockedDraggableAppRow?
    private var workspaceObserver: NSObjectProtocol?
    var settingsWindowID: CGWindowID?
    var dragging = false
    var droppedWaitingGrant = false
    private var dropStartedAt: Date?
    var presentedAt: Date?
    var activeLang: ResolvedStudioLanguage = AppLanguageMode.system.resolved()

    var currentPanelTitle: String? { panel?.title }

    func present(kind: PermissionGuideKind, store: AppStore) {
        let lang = (AppLanguageMode(rawValue: UserDefaults.standard.string(forKey: "geminiStudioLanguage") ?? "") ?? .system).resolved()
        let previousApp = NSWorkspace.shared.frontmostApplication
        dismiss(activatePrevious: false)

        self.kind = kind
        self.store = store
        self.activeLang = lang
        self.returnApplication = previousApp?.bundleIdentifier == "com.apple.systempreferences" ? nil : previousApp
        self.presentedAt = Date()
        store.openPermissionSettings(for: kind)

        let appURL = store.resolvedAppBundleURL()
        let appName = appURL.lastPathComponent
        let newPanel = DockedGuidePanel(contentRect: NSRect(x: 0, y: 0, width: 320, height: 156), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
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
        newPanel.onDismiss = { [weak self] in self?.dismiss(activatePrevious: true) }

        let surface = NSVisualEffectView()
        surface.material = .popover; surface.blendingMode = .behindWindow; surface.state = .active
        surface.wantsLayer = true
        surface.layer?.cornerRadius = 18; surface.layer?.borderWidth = 0.5
        surface.layer?.borderColor = NSColor.separatorColor.cgColor; surface.layer?.masksToBounds = true
        surface.maskImage = Self.roundedMask(radius: 18)
        newPanel.contentView = surface

        let arrow = NSImageView()
        arrow.image = NSImage(systemSymbolName: "arrow.up", accessibilityDescription: nil)?.withSymbolConfiguration(.init(pointSize: 24, weight: .semibold))
        arrow.contentTintColor = .systemBlue; arrow.translatesAutoresizingMaskIntoConstraints = false

        let instruction = NSTextField(wrappingLabelWithString: Self.instructionText(for: kind, appName: appName, lang: lang))
        instruction.font = .systemFont(ofSize: 13.5); instruction.textColor = .secondaryLabelColor
        instruction.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        let headingInset = NSView(); headingInset.translatesAutoresizingMaskIntoConstraints = false
        let heading = NSStackView(views: [headingInset, arrow, instruction])
        heading.orientation = .horizontal; heading.alignment = .centerY; heading.spacing = 10

        let backLabel = lang.text(zh: "返回 Gemini Web Studio", en: "Back to Gemini Web Studio")
        let backButton = NSButton(image: NSImage(systemSymbolName: "chevron.left", accessibilityDescription: backLabel) ?? NSImage(), target: self, action: #selector(goBack))
        backButton.bezelStyle = .circular; backButton.toolTip = backLabel; backButton.setAccessibilityLabel(backLabel)
        backButton.translatesAutoresizingMaskIntoConstraints = false

        let appTile = DockedDraggableAppRow(
            appURL: appURL,
            finderLabel: lang.text(zh: "在访达中显示", en: "Show in Finder"),
            dragHint: lang.text(zh: "向上拖入列表", en: "Drag up into list"),
            dragBegan: { [weak self, weak newPanel] in
                guard let self, let newPanel, self.panel === newPanel else { return }
                self.dragging = true
                newPanel.ignoresMouseEvents = true
                newPanel.animator().alphaValue = 0.22
            },
            dragEnded: { [weak self, weak newPanel] operation in
                guard let self, let newPanel, self.panel === newPanel else { return }
                self.dragging = false
                newPanel.ignoresMouseEvents = false
                if operation.isEmpty {
                    self.droppedWaitingGrant = false; newPanel.animator().alphaValue = 1.0; self.update()
                } else {
                    self.droppedWaitingGrant = true; self.dropStartedAt = Date(); newPanel.animator().alphaValue = 0.65
                }
            },
            reportFailure: { [weak self] in
                guard let self else { return }
                self.showFailure(self.activeLang.text(zh: "找不到 Gemini Web Studio.app，请确认已安装到 ~/Applications。", en: "Gemini Web Studio.app could not be located. Ensure it is installed in ~/Applications."))
            }
        )
        newPanel.initialFirstResponder = appTile

        let row = NSStackView(views: [backButton, appTile])
        row.orientation = .horizontal; row.alignment = .centerY; row.spacing = 12
        let failure = NSTextField(wrappingLabelWithString: "")
        failure.font = .systemFont(ofSize: 12); failure.textColor = .systemRed; failure.isHidden = true
        let content = NSStackView(views: [heading, row, failure])
        content.orientation = .vertical; content.alignment = .leading; content.spacing = 10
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
            arrow.widthAnchor.constraint(equalToConstant: 26), arrow.heightAnchor.constraint(equalToConstant: 28),
            backButton.widthAnchor.constraint(equalToConstant: 30), backButton.heightAnchor.constraint(equalToConstant: 30),
            appTile.heightAnchor.constraint(equalToConstant: 44),
        ])

        self.panel = newPanel; self.instructionLabel = instruction; self.failureLabel = failure
        self.arrowView = arrow; self.appTile = appTile
        update()

        workspaceObserver = NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.update() }
        }
        let pollTimer = Timer(timeInterval: 0.16, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.update() } }
        self.timer = pollTimer
        RunLoop.main.add(pollTimer, forMode: .common)
    }

    func close() { dismiss(activatePrevious: false) }
    func windowWillClose(_ notification: Notification) { if (notification.object as? NSWindow) === panel { dismiss(activatePrevious: false) } }
    @objc private func goBack() { dismiss(activatePrevious: true) }

    func dismiss(activatePrevious: Bool, cancelApprovalTask: Bool = true) {
        timer?.invalidate(); timer = nil
        if let workspaceObserver { NSWorkspace.shared.notificationCenter.removeObserver(workspaceObserver); self.workspaceObserver = nil }
        if cancelApprovalTask { approvalTask?.cancel(); approvalTask = nil }
        let previous = returnApplication; returnApplication = nil
        let window = panel; panel = nil
        instructionLabel = nil; failureLabel = nil; arrowView = nil; appTile = nil
        settingsWindowID = nil; dragging = false; droppedWaitingGrant = false; dropStartedAt = nil; presentedAt = nil
        window?.close()
        if activatePrevious, let previous, !previous.isTerminated { _ = previous.activate(options: []) }
    }

    private func showFailure(_ message: String) { failureLabel?.stringValue = message; failureLabel?.isHidden = false; updatePosition() }

    private func update() {
        guard panel != nil, !dragging else { return }
        if let store, store.isPermissionGranted(kind) {
            let approvedKind = kind; let lang = activeLang
            approvalTask?.cancel()
            dismiss(activatePrevious: true, cancelApprovalTask: false)
            approvalTask = Task { @MainActor [weak self] in
                await store.refreshModulesAndPermissions()
                guard !Task.isCancelled else { return }
                if approvedKind == .accessibility {
                    await store.migrateApproverToStudioHost()
                    guard !Task.isCancelled else { return }
                    store.lastBanner = lang.text(zh: "辅助功能已批准 — 后台自动批准已自动切换为 Studio 原生托管模式（不再依赖 cua-driver）。", en: "Accessibility granted — auto-approver switched to Native Studio Host (no cua-driver needed).")
                } else {
                    store.lastBanner = lang.text(zh: "完全磁盘访问已批准 — 后台 Chrome Cookie 刷新已就绪。", en: "Full Disk Access granted — background Chrome cookie refresh is ready.")
                }
                self?.approvalTask = nil
            }
            return
        }
        if droppedWaitingGrant {
            if let started = dropStartedAt, Date().timeIntervalSince(started) < 12.0 { return }
            droppedWaitingGrant = false
        }
        updatePosition()
    }

    func updatePosition() {
        guard let panel, !dragging, let primary = NSScreen.screens.first else { return }
        let targets = Self.settingsWindows(primaryHeight: primary.frame.height)
        let target = PermissionGuidePlacement.target(in: targets.map { PermissionGuideWindow(id: $0.id, frame: $0.frame) }, pinned: settingsWindowID)
        if let target {
            settingsWindowID = target.id
            applyGuideStage(windowTitle: targets.first { $0.id == target.id }?.title)
        } else if settingsWindowID != nil {
            dismiss(activatePrevious: false); return
        } else if let presentedAt, Date().timeIntervalSince(presentedAt) < 2.5 {
            return
        }

        let hasAuthSheet = Self.hasAuthenticationSheet()
        let front = NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? ""
        let own = Bundle.main.bundleIdentifier ?? ""
        let allowedBundles: Set<String> = ["com.apple.systempreferences", "com.apple.SecurityAgent", "com.apple.LocalAuthentication.UIAgent", "com.apple.CoreServicesUIAgent"]
        let contextActive = hasAuthSheet || (presentedAt.map { Date().timeIntervalSince($0) < 2.5 } ?? false) || allowedBundles.contains(front) || (!own.isEmpty && front == own)
        guard contextActive else { if panel.isVisible { panel.orderOut(nil) }; return }

        let ref = target?.frame ?? primary.frame
        let screen = NSScreen.screens.max {
            let a = $0.frame.intersection(ref), b = $1.frame.intersection(ref)
            return (a.isNull ? 0 : a.width * a.height) < (b.isNull ? 0 : b.width * b.height)
        } ?? primary

        let width = min(324, screen.visibleFrame.width - 24)
        instructionLabel?.preferredMaxLayoutWidth = width - 110
        failureLabel?.preferredMaxLayoutWidth = width - 32
        let h = max(136, ceil(max(36, instructionLabel?.fittingSize.height ?? 36) + 82 + (failureLabel?.isHidden == false ? 10 + (failureLabel?.fittingSize.height ?? 0) : 0)))
        let placed = PermissionGuidePlacement.sideDockedFrame(settings: target?.frame, visible: screen.visibleFrame, size: CGSize(width: width, height: h))
        let symbol = placed.dockSide == "right" ? "arrow.left" : (placed.dockSide == "left" ? "arrow.right" : "arrow.up")
        arrowView?.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?.withSymbolConfiguration(.init(pointSize: 22, weight: .semibold))

        let desiredLevel: NSWindow.Level = hasAuthSheet ? .normal : .floating
        if panel.level != desiredLevel { panel.level = desiredLevel }
        if panel.frame != placed.frame { panel.setFrame(placed.frame, display: true); panel.invalidateShadow() }
        if !panel.isVisible { panel.alphaValue = droppedWaitingGrant ? 0.65 : 1.0; panel.orderFrontRegardless() }
        else if !droppedWaitingGrant && panel.alphaValue < 0.99 { panel.alphaValue = 1.0 }
    }

    static func hasAuthenticationSheet() -> Bool {
        guard let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else { return false }
        return windows.contains { w in
            let owner = (w[kCGWindowOwnerName as String] as? String) ?? ""
            return owner.localizedCaseInsensitiveContains("SecurityAgent") || owner.localizedCaseInsensitiveContains("LocalAuthentication") || owner.localizedCaseInsensitiveContains("CoreServicesUIAgent")
        }
    }

    func applyGuideStage(windowTitle: String?) {
        let appName = store?.resolvedAppBundleURL().lastPathComponent ?? currentPanelTitle ?? "Gemini Web Studio.app"
        let stage = PermissionGuidePlacement.stage(for: kind, settingsWindowTitle: windowTitle)
        instructionLabel?.stringValue = Self.instructionText(for: kind, appName: appName, lang: activeLang, stage: stage, windowTitle: windowTitle)
        let waitSubpane = (kind == .fullDiskAccess && stage == .navigateToSubpane)
        appTile?.alphaValue = waitSubpane ? 0.65 : 1.0
        appTile?.updateDragHint(waitSubpane ? activeLang.text(zh: "点进列表后再拖入", en: "Open list first") : activeLang.text(zh: "向上拖入列表", en: "Drag up into list"))
    }

    static func instructionText(for kind: PermissionGuideKind, appName: String, lang: ResolvedStudioLanguage, stage: PermissionGuideStage = .readyToDrop, windowTitle: String? = nil) -> String {
        switch kind {
        case .accessibility:
            return lang.text(zh: "将下方的 \(appName) 直接向上拖入辅助功能 / 系统与 App 保护覆盖列表（若已有旧项未生效，先点「-」移除再拖入）", en: "Drag \(appName) straight up into Accessibility / System & App Protection above (if already listed, remove with '-' and re-drop).")
        case .fullDiskAccess:
            if stage == .navigateToSubpane {
                return lang.text(zh: "第 1 步 / 共 2 步：请先点击上方列表中的「完全磁盘访问权限」，进入后再拖入下方图标", en: "Step 1 of 2: Click \"Full Disk Access\" in the Privacy & Security list above first, then drag the icon below")
            }
            let lower = (windowTitle?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "").lowercased()
            if lower.contains("完全磁盘") || lower.contains("full disk") {
                return lang.text(zh: "第 2 步 / 共 2 步：已进入完全磁盘访问权限 — 将下方 \(appName) 向上拖入列表并确认", en: "Step 2 of 2: Inside Full Disk Access — drag \(appName) straight up into the list")
            }
            return lang.text(zh: "若系统设置停留在「隐私与安全」，请先点进「完全磁盘访问权限」，再将下方 \(appName) 向上拖入列表", en: "If System Settings stopped on Privacy & Security, click \"Full Disk Access\" first, then drag \(appName) up into the list.")
        case .automation:
            return lang.text(zh: "在上方自动化列表中开启 \(appName) 对 Gemini 的控制权限", en: "Enable \(appName) automation access for Gemini in the list above.")
        }
    }

    static func settingsWindows(primaryHeight: CGFloat) -> [(id: CGWindowID, frame: CGRect, title: String?)] {
        guard let windows = CGWindowListCopyWindowInfo(.optionOnScreenOnly, kCGNullWindowID) as? [[String: Any]] else { return [] }
        let settingsPID = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.systempreferences").first?.processIdentifier
        let axTitle = settingsPID.flatMap(focusedSettingsWindowTitle)
        let names: Set<String> = ["System Settings", "System Preferences", "系统设置", "系统偏好设置"]
        return windows.compactMap { w in
            let ownerPID = (w[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value
            let ownerName = (w[kCGWindowOwnerName as String] as? String) ?? ""
            guard (settingsPID != nil && ownerPID == settingsPID) || names.contains(ownerName),
                  (w[kCGWindowLayer as String] as? NSNumber)?.intValue == 0,
                  let id = w[kCGWindowNumber as String] as? NSNumber,
                  let bounds = w[kCGWindowBounds as String] as? [String: Any],
                  let rect = CGRect(dictionaryRepresentation: bounds as CFDictionary),
                  rect.width > 200, rect.height > 200
            else { return nil }
            let cgTitle = (w[kCGWindowName as String] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
            return (id.uint32Value, CGRect(x: rect.minX, y: primaryHeight - rect.maxY, width: rect.width, height: rect.height), axTitle ?? (cgTitle?.isEmpty == false ? cgTitle : nil))
        }
    }

    @MainActor
    private static func focusedSettingsWindowTitle(pid: pid_t) -> String? {
        guard AXIsProcessTrusted() else { return nil }
        let axApp = AXUIElementCreateApplication(pid)
        for attr in [kAXFocusedWindowAttribute as CFString, kAXMainWindowAttribute as CFString] {
            var val: CFTypeRef?
            guard AXUIElementCopyAttributeValue(axApp, attr, &val) == .success, let ref = val, CFGetTypeID(ref) == AXUIElementGetTypeID() else { continue }
            var titleVal: CFTypeRef?
            if AXUIElementCopyAttributeValue(unsafeDowncast(ref, to: AXUIElement.self), kAXTitleAttribute as CFString, &titleVal) == .success,
               let t = (titleVal as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !t.isEmpty { return t }
        }
        return nil
    }

    static func roundedMask(radius: CGFloat) -> NSImage {
        let image = NSImage(size: NSSize(width: radius * 2 + 1, height: radius * 2 + 1), flipped: false) { rect in
            NSColor.black.setFill()
            NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius).fill()
            return true
        }
        image.capInsets = NSEdgeInsets(top: radius, left: radius, bottom: radius, right: radius)
        image.resizingMode = .stretch
        return image
    }
}
