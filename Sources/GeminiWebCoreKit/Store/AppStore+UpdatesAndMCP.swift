import Foundation

@MainActor
extension AppStore {
    public func checkForUpdates(silent: Bool = false) async {
        guard !isCheckingUpdates else { return }
        isCheckingUpdates = true
        defer { isCheckingUpdates = false }
        let status = await updateService.checkForUpdates()
        updateStatus = status
        if !silent {
            let lang = currentLanguage()
            if let err = status.errorMessage {
                lastError = lang.text(zh: "检查更新失败：\(err)", en: "Update check: \(err)")
                lastErrorWasTelemetry = false
                lastErrorRequiresSettings = false
            } else if status.updateAvailable {
                if let tag = status.latestTag, status.canHotUpdateBinary {
                    lastBanner = lang.text(
                        zh: "发现新版本 \(tag)，可一键热更新。",
                        en: "New release \(tag) is ready for one-click hot update."
                    )
                } else {
                    lastBanner = lang.text(
                        zh: "发现新更新：origin/main 领先 \(status.commitsBehind) 个提交。",
                        en: "Update available: \(status.commitsBehind) new commit(s) on origin/main."
                    )
                }
                lastError = nil
                lastErrorRequiresSettings = false
            } else {
                let currentVer = "v\(status.currentVersion)"
                lastBanner = lang.text(
                    zh: "Gemini Web Studio 已是最新 (\(currentVer))。",
                    en: "Gemini Web Studio is up to date (\(currentVer))."
                )
                lastError = nil
                lastErrorRequiresSettings = false
            }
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
        let result = await updateService.applyUpdate(
            preferReleaseBinary: preferReleaseBinary,
            cachedStatus: updateStatus,
            onProgress: { [weak self] stage, fraction in
                Task { @MainActor [weak self] in
                    self?.updateStageText = stage
                    self?.updateProgress = fraction
                }
            }
        )
        if result.ok {
            lastBanner = result.message
            lastError = nil
            lastErrorRequiresSettings = false
            if result.shouldRelaunch {
                UpdateService.scheduleRelaunchAndTerminate(appPath: updateService.resolvedInstallDestination())
                return true
            }
        } else {
            lastError = result.message
            lastErrorWasTelemetry = false
            lastErrorRequiresSettings = false
        }
        return false
    }

    public func refreshMCPMonitor() async {
        guard !isRefreshingMCPMonitor else { return }
        isRefreshingMCPMonitor = true
        defer { isRefreshingMCPMonitor = false }

        let gen = connectionGeneration
        let homeDir = moduleManager.homeDirectory
        let client = makeClient()
        let isRemoteGateway = client.map { !Self.isLoopbackHost($0.baseURL) } ?? false

        if isRemoteGateway, let client {
            if let remote = try? await client.fetchMCPStatus() {
                guard gen == connectionGeneration else { return }
                mcpMonitor = remote
                return
            }
        }

        let localSnapshot = await Task.detached(priority: .utility) {
            MCPMonitorService(homeDirectory: homeDir).snapshot()
        }.value
        guard gen == connectionGeneration else { return }

        if localSnapshot.available {
            mcpMonitor = localSnapshot
            return
        }

        if !isRemoteGateway, let client {
            if let remote = try? await client.fetchMCPStatus() {
                guard gen == connectionGeneration else { return }
                mcpMonitor = remote
                return
            }
        }

        guard gen == connectionGeneration else { return }
        mcpMonitor = localSnapshot
    }

    private nonisolated static func isLoopbackHost(_ url: URL) -> Bool {
        guard let host = url.host?.lowercased() else { return true }
        return host == "127.0.0.1" || host == "localhost" || host == "::1" || host == "[::1]"
    }
}
