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
            launchAtLoginEnabled = launchAtLoginService.isEnabled()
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
        } catch {
            launchAtLoginEnabled = launchAtLoginService.isEnabled()
            lastError = error.localizedDescription
            lastErrorWasTelemetry = false
            lastErrorRequiresSettings = false
        }
    }
}
