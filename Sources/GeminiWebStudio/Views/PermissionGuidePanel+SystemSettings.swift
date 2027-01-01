import AppKit
import ApplicationServices
import CoreGraphics
import GeminiWebCoreKit

extension PermissionGuideWindowController {
    static func hasAuthenticationSheet() -> Bool {
        guard let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else {
            return false
        }
        for w in windows {
            let owner = (w[kCGWindowOwnerName as String] as? String) ?? ""
            if owner.localizedCaseInsensitiveContains("SecurityAgent")
                || owner.localizedCaseInsensitiveContains("LocalAuthentication")
                || owner.localizedCaseInsensitiveContains("CoreServicesUIAgent") {
                return true
            }
        }
        return false
    }

    func applyGuideStage(windowTitle: String?) {
        let appName = store?.resolvedAppBundleURL().lastPathComponent ?? currentPanelTitle ?? "Gemini Web Studio.app"
        let stage = PermissionGuidePlacement.stage(for: kind, settingsWindowTitle: windowTitle)
        instructionLabel?.stringValue = Self.instructionText(
            for: kind,
            appName: appName,
            lang: activeLang,
            stage: stage,
            windowTitle: windowTitle
        )
        if kind == .fullDiskAccess && stage == .navigateToSubpane {
            appTile?.alphaValue = 0.65
            appTile?.updateDragHint(activeLang.text(zh: "点进列表后再拖入", en: "Open list first"))
        } else {
            appTile?.alphaValue = 1.0
            appTile?.updateDragHint(activeLang.text(zh: "向上拖入列表", en: "Drag up into list"))
        }
    }

    static func instructionText(
        for kind: PermissionGuideKind,
        appName: String,
        lang: ResolvedStudioLanguage,
        stage: PermissionGuideStage = .readyToDrop,
        windowTitle: String? = nil
    ) -> String {
        switch kind {
        case .accessibility:
            return lang.text(
                zh: "将下方的 \(appName) 直接向上拖入辅助功能 / 系统与 App 保护覆盖列表（若已有旧项未生效，先点「-」移除再拖入）",
                en: "Drag \(appName) straight up into Accessibility / System & App Protection above (if already listed, remove with '-' and re-drop)."
            )
        case .fullDiskAccess:
            if stage == .navigateToSubpane {
                return lang.text(
                    zh: "第 1 步 / 共 2 步：请先点击上方列表中的「完全磁盘访问权限」，进入后再拖入下方图标",
                    en: "Step 1 of 2: Click \"Full Disk Access\" in the Privacy & Security list above first, then drag the icon below"
                )
            }
            let trimmed = windowTitle?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let lower = trimmed.lowercased()
            if lower.contains("完全磁盘") || lower.contains("full disk") {
                return lang.text(
                    zh: "第 2 步 / 共 2 步：已进入完全磁盘访问权限 — 将下方 \(appName) 向上拖入列表并确认",
                    en: "Step 2 of 2: Inside Full Disk Access — drag \(appName) straight up into the list"
                )
            }
            return lang.text(
                zh: "若系统设置停留在「隐私与安全」，请先点进「完全磁盘访问权限」，再将下方 \(appName) 向上拖入列表",
                en: "If System Settings stopped on Privacy & Security, click \"Full Disk Access\" first, then drag \(appName) up into the list."
            )
        case .automation:
            return lang.text(
                zh: "在上方自动化列表中开启 \(appName) 对 Gemini 的控制权限",
                en: "Enable \(appName) automation access for Gemini in the list above."
            )
        }
    }

    static func settingsWindows(primaryHeight: CGFloat) -> [(id: CGWindowID, frame: CGRect, title: String?)] {
        guard let windows = CGWindowListCopyWindowInfo(.optionOnScreenOnly, kCGNullWindowID) as? [[String: Any]] else {
            return []
        }
        let settingsApp = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.systempreferences").first
        let settingsPID = settingsApp?.processIdentifier
        let axTitle = settingsPID.flatMap { focusedSettingsWindowTitle(pid: $0) }
        return windows.compactMap { window -> (id: CGWindowID, frame: CGRect, title: String?)? in
            let ownerPID = (window[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value
            let ownerName = (window[kCGWindowOwnerName as String] as? String) ?? ""
            let matchesPID = settingsPID != nil && ownerPID == settingsPID
            let matchesName = ownerName == "System Settings" || ownerName == "System Preferences"
                || ownerName == "系统设置" || ownerName == "系统偏好设置"
            guard (matchesPID || matchesName),
                  (window[kCGWindowLayer as String] as? NSNumber)?.intValue == 0,
                  let id = window[kCGWindowNumber as String] as? NSNumber,
                  let bounds = window[kCGWindowBounds as String] as? [String: Any],
                  let rect = CGRect(dictionaryRepresentation: bounds as CFDictionary),
                  rect.width > 200,
                  rect.height > 200 else {
                return nil
            }
            let cgTitle = (window[kCGWindowName as String] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
            let resolvedTitle = axTitle ?? ((cgTitle?.isEmpty == false) ? cgTitle : nil)
            return (
                id: id.uint32Value,
                frame: CGRect(x: rect.minX, y: primaryHeight - rect.maxY, width: rect.width, height: rect.height),
                title: resolvedTitle
            )
        }
    }

    @MainActor
    private static func focusedSettingsWindowTitle(pid: pid_t) -> String? {
        guard AXIsProcessTrusted() else { return nil }
        let axApp = AXUIElementCreateApplication(pid)
        for attr in [kAXFocusedWindowAttribute as CFString, kAXMainWindowAttribute as CFString] {
            var value: CFTypeRef?
            guard AXUIElementCopyAttributeValue(axApp, attr, &value) == .success,
                  let windowRef = value,
                  CFGetTypeID(windowRef) == AXUIElementGetTypeID() else { continue }
            let element = unsafeDowncast(windowRef, to: AXUIElement.self)
            var titleValue: CFTypeRef?
            if AXUIElementCopyAttributeValue(element, kAXTitleAttribute as CFString, &titleValue) == .success,
               let title = titleValue as? String {
                let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty { return trimmed }
            }
        }
        return nil
    }

    static func roundedMask(radius: CGFloat) -> NSImage {
        let size = NSSize(width: radius * 2 + 1, height: radius * 2 + 1)
        let image = NSImage(size: size, flipped: false) { rect in
            NSColor.black.setFill()
            NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius).fill()
            return true
        }
        image.capInsets = NSEdgeInsets(top: radius, left: radius, bottom: radius, right: radius)
        image.resizingMode = .stretch
        return image
    }
}
