import Foundation

@MainActor
extension AppStore {
    public func openAccessibilitySettings() {
        permissionsService.openAccessibilitySettings()
    }

    public func openFullDiskAccessSettings() {
        permissionsService.openFullDiskAccessSettings()
    }

    public func openPermissionSettings(for kind: PermissionGuideKind) {
        permissionsService.openSettings(for: kind)
    }

    public func isPermissionGranted(_ kind: PermissionGuideKind) -> Bool {
        permissionsService.isGranted(kind)
    }

    public func resolvedAppBundleURL() -> URL {
        permissionsService.resolvedAppBundleURL()
    }

    public func refreshLaunchAtLoginState() {
        launchAtLoginEnabled = launchAtLoginService.isEnabled()
    }

    public func setLaunchAtLogin(_ enabled: Bool, isChinese: Bool = false) {
        setLaunchAtLogin(enabled, lang: isChinese ? .zhHans : .en)
    }

    public func setLaunchAtLogin(_ enabled: Bool, lang: ResolvedStudioLanguage) {
        do {
            try launchAtLoginService.setEnabled(enabled)
            let observedEnabled = launchAtLoginService.isEnabled()
            launchAtLoginEnabled = observedEnabled
            if observedEnabled == enabled {
                if enabled {
                    lastBanner = lang.text(
                        zh: "已启用开机自动启动（登录时将在菜单栏就绪）。",
                        en: "Launch at Login enabled (Studio will start in the menu bar after reboot)."
                    )
                } else {
                    lastBanner = lang.text(
                        zh: "已关闭开机自动启动。",
                        en: "Launch at Login disabled."
                    )
                }
                lastError = nil
                lastErrorWasTelemetry = false
                lastErrorRequiresSettings = false
            } else {
                lastError = lang.text(
                    zh: "开机自动启动状态与期望不一致（期望 \(enabled ? "开启" : "关闭")，实际 \(observedEnabled ? "开启" : "关闭")）。",
                    en: "Launch at Login state mismatch (expected \(enabled ? "enabled" : "disabled"), observed \(observedEnabled ? "enabled" : "disabled"))."
                )
                lastErrorWasTelemetry = false
                lastErrorRequiresSettings = false
            }
        } catch {
            let observedEnabled = launchAtLoginService.isEnabled()
            launchAtLoginEnabled = observedEnabled
            let stateHint = lang.text(
                zh: "当前状态：\(observedEnabled ? "已开启" : "未开启")",
                en: "current state: \(observedEnabled ? "enabled" : "disabled")"
            )
            lastError = "\(error.localizedDescription) (\(stateHint))"
            lastErrorWasTelemetry = false
            lastErrorRequiresSettings = false
        }
    }
}
