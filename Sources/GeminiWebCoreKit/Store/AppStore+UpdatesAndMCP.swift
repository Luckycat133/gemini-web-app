import Foundation

@MainActor
extension AppStore {
    public func checkForUpdates(silent: Bool = false) async {
        guard !isCheckingUpdates else { return }
        isCheckingUpdates = true
        defer { isCheckingUpdates = false }
        let status = await updateService.checkForUpdates()
        updateStatus = status
        guard !silent else { return }
        let lang = currentLanguage()
        if let err = status.errorMessage {
            setActionError(lang.text(zh: "检查更新失败：\(err)", en: "Update check: \(err)"))
        } else if status.updateAvailable {
            let msg = (status.latestTag != nil && status.canHotUpdateBinary)
                ? lang.text(zh: "发现新版本 \(status.latestTag!)，可一键热更新。", en: "New release \(status.latestTag!) is ready for one-click hot update.")
                : lang.text(zh: "发现新更新：origin/main 领先 \(status.commitsBehind) 个提交。", en: "Update available: \(status.commitsBehind) new commit(s) on origin/main.")
            setActionSuccess(msg)
        } else {
            let currentVer = "v\(status.currentVersion)"
            setActionSuccess(lang.text(zh: "Gemini Web Studio 已是最新 (\(currentVer))。", en: "Gemini Web Studio is up to date (\(currentVer))."))
        }
    }

    public func installUpdateAndRelaunch(preferReleaseBinary: Bool = true) async -> Bool {
        guard !isUpdatingApp else { return false }
        isUpdatingApp = true
        updateStageText = currentLanguage().text(zh: "正在准备更新…", en: "Preparing update…")
        updateProgress = 0.05
        defer {
            isUpdatingApp = false
            updateStageText = nil
            updateProgress = nil
        }
        let result = await updateService.applyUpdate(preferReleaseBinary: preferReleaseBinary, cachedStatus: updateStatus) { [weak self] stage, fraction in
            Task { @MainActor [weak self] in
                self?.updateStageText = stage
                self?.updateProgress = fraction
            }
        }
        guard result.ok else {
            setActionError(result.message)
            return false
        }
        setActionSuccess(result.message)
        if result.shouldRelaunch {
            UpdateService.scheduleRelaunchAndTerminate(appPath: updateService.resolvedInstallDestination())
            return true
        }
        return false
    }

    public func refreshMCPMonitor() async {
        guard !isRefreshingMCPMonitor else { return }
        isRefreshingMCPMonitor = true
        defer { isRefreshingMCPMonitor = false }
        let gen = connectionGeneration, homeDir = moduleManager.homeDirectory, client = makeClient()
        let isRemote = client.map { !ClientConnectService.isLoopbackGatewayURL($0.baseURL.absoluteString) } ?? false
        if isRemote, let client, let remote = try? await client.fetchMCPStatus() {
            if gen == connectionGeneration { mcpMonitor = remote }
            return
        }
        let localSnapshot = await Task.detached(priority: .utility) { MCPMonitorService(homeDirectory: homeDir).snapshot() }.value
        guard gen == connectionGeneration else { return }
        if !localSnapshot.available, !isRemote, let client, let remote = try? await client.fetchMCPStatus() {
            if gen == connectionGeneration { mcpMonitor = remote }
            return
        }
        mcpMonitor = localSnapshot
    }

    public func openAccessibilitySettings() { permissionsService.openAccessibilitySettings() }
    public func openFullDiskAccessSettings() { permissionsService.openFullDiskAccessSettings() }
    public func openPermissionSettings(for kind: PermissionGuideKind) { permissionsService.openSettings(for: kind) }
    public func isPermissionGranted(_ kind: PermissionGuideKind) -> Bool { permissionsService.isGranted(kind) }
    public func resolvedAppBundleURL() -> URL { permissionsService.resolvedAppBundleURL() }
    public func refreshLaunchAtLoginState() { launchAtLoginEnabled = launchAtLoginService.isEnabled() }

    public func setLaunchAtLogin(_ enabled: Bool, isChinese: Bool = false) {
        setLaunchAtLogin(enabled, lang: isChinese ? .zhHans : .en)
    }

    public func setLaunchAtLogin(_ enabled: Bool, lang: ResolvedStudioLanguage) {
        do {
            try launchAtLoginService.setEnabled(enabled)
            let observed = launchAtLoginService.isEnabled()
            launchAtLoginEnabled = observed
            if observed == enabled {
                setActionSuccess(enabled
                    ? lang.text(zh: "已启用开机自动启动（登录时将在菜单栏就绪）。", en: "Launch at Login enabled (Studio will start in the menu bar after reboot).")
                    : lang.text(zh: "已关闭开机自动启动。", en: "Launch at Login disabled."))
            } else {
                setActionError(lang.text(
                    zh: "开机自动启动状态与期望不一致（期望 \(enabled ? "开启" : "关闭")，实际 \(observed ? "开启" : "关闭")）。",
                    en: "Launch at Login state mismatch (expected \(enabled ? "enabled" : "disabled"), observed \(observed ? "enabled" : "disabled"))."
                ))
            }
        } catch {
            let observed = launchAtLoginService.isEnabled()
            launchAtLoginEnabled = observed
            let hint = lang.text(zh: "当前状态：\(observed ? "已开启" : "未开启")", en: "current state: \(observed ? "enabled" : "disabled")")
            setActionError("\(error.localizedDescription) (\(hint))")
        }
    }
}
