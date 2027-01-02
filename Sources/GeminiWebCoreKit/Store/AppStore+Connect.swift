import Foundation

@MainActor
extension AppStore {
    public var connectEndpointSummary: GatewayEndpointSummary {
        let baseModels: [String]
        switch health?.accountTier?.lowercased() {
        case "free":
            baseModels = ["gemini-4-auto"]
        case "plus":
            baseModels = ["gemini-4-auto", "gemini-4-helium"]
        case "pro":
            baseModels = ["gemini-4-auto", "gemini-4-helium", "gemini-4-neon"]
        default:
            baseModels = ClientConnectService.defaultModels
        }

        let models: [String]
        if let psModels = health?.processSessionModels, !psModels.isEmpty {
            let mapped = psModels.map { raw -> String in
                let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
                return trimmed.hasPrefix("gemini-") ? trimmed : "gemini-4-\(trimmed)"
            }
            let extra = mapped.filter { !baseModels.contains($0) && !ClientConnectService.defaultModels.contains($0) }
            models = baseModels + extra
        } else {
            models = baseModels
        }

        return clientConnectService.endpointSummary(
            baseURL: gatewayBaseURL,
            apiKey: apiKey,
            liveModels: models
        )
    }

    public var effectiveConnectModel: String {
        let available = connectEndpointSummary.models
        if available.contains(selectedConnectModel) {
            return selectedConnectModel
        }
        return available.first ?? selectedConnectModel
    }

    public func curlResponsesTestCommand() -> String {
        clientConnectService.curlResponsesTestCommand(
            baseURL: gatewayBaseURL,
            apiKey: apiKey,
            model: effectiveConnectModel
        )
    }

    public func runEndpointPreflight() async {
        guard !isRunningPreflight else { return }
        let gen = connectionGeneration
        guard let url = Self.validatedGatewayURL(gatewayBaseURL) else {
            let lang = currentLanguage()
            lastError = lang.text(
                zh: "网关地址无效（必须以 http:// 或 https:// 开头）：\(gatewayBaseURL)",
                en: "Invalid gateway URL (must start with http:// or https://): \(gatewayBaseURL)"
            )
            lastErrorWasTelemetry = false
            lastErrorRequiresSettings = true
            return
        }
        isRunningPreflight = true
        defer { isRunningPreflight = false }
        let svc = EndpointPreflightService(urlSession: urlSession)
        let report = await svc.run(baseURL: url, apiKey: apiKey)
        guard gen == connectionGeneration else { return }
        endpointPreflight = report
    }

    public func refreshClientConnections() async {
        connectRefreshGeneration &+= 1
        let gen = connectRefreshGeneration
        let svc = clientConnectService
        let lanSvc = LANSharingService()
        let baseURL = gatewayBaseURL
        let key = apiKey
        let model = effectiveConnectModel
        let (statuses, lanStatus) = await Task.detached(priority: .utility) {
            (
                svc.detectAll(baseURL: baseURL, apiKey: key, selectedModel: model),
                lanSvc.status()
            )
        }.value
        guard gen == connectRefreshGeneration else { return }
        clientConnections = statuses
        lanSharingEnabled = lanStatus.enabled
        lanSharingURL = lanStatus.shareBaseURL
    }

    public func remoteSyncBundle() -> RemoteSyncBundle {
        clientConnectService.remoteSyncBundle(
            targetBaseURL: lanSharingURL ?? gatewayBaseURL,
            apiKey: apiKey,
            model: effectiveConnectModel
        )
    }

    public func setLANSharing(
        enabled: Bool,
        customAPIKey: String? = nil,
        requireAPIKey: Bool = false
    ) async {
        guard !lanSharingBusy else { return }
        lanSharingBusy = true
        defer { lanSharingBusy = false }

        let lanSvc = LANSharingService()
        do {
            let status = try await lanSvc.setLANSharing(
                enabled: enabled,
                customAPIKey: customAPIKey,
                requireAPIKey: requireAPIKey
            )
            lanSharingEnabled = status.enabled
            lanSharingURL = status.shareBaseURL
            if ClientConnectService.isLoopbackGatewayURL(gatewayBaseURL) {
                apiKey = status.apiKey
            } else if status.generatedNewKey && !status.apiKey.isEmpty {
                apiKey = status.apiKey
            }
            await refreshClientConnections()
            await refreshAll()
        } catch {
            lastError = error.localizedDescription
            lastErrorWasTelemetry = false
        }
    }

    public func configureClient(
        _ client: ConnectClientID,
        activateAsDefault: Bool = false
    ) async {
        guard !mutatingConnectClients.contains(client) else { return }
        mutatingConnectClients.insert(client)
        defer { mutatingConnectClients.remove(client) }

        let svc = clientConnectService
        let baseURL = gatewayBaseURL
        let key = apiKey
        let model = effectiveConnectModel
        let liveModels = connectEndpointSummary.models
        do {
            let message = try await Task.detached(priority: .userInitiated) {
                try svc.configure(
                    client: client,
                    baseURL: baseURL,
                    apiKey: key,
                    selectedModel: model,
                    activateAsDefault: activateAsDefault,
                    models: liveModels
                )
            }.value
            showBanner(message)
            lastError = nil
            lastErrorWasTelemetry = false
            lastErrorRequiresSettings = false
            await refreshClientConnections()
        } catch {
            lastError = error.localizedDescription
            lastErrorWasTelemetry = false
        }
    }

    public func setCodexDefaultProvider(enabled: Bool) async {
        guard !mutatingConnectClients.contains(.codex) else { return }
        mutatingConnectClients.insert(.codex)
        defer { mutatingConnectClients.remove(.codex) }

        let svc = clientConnectService
        let model = effectiveConnectModel
        let liveModels = connectEndpointSummary.models
        do {
            let message = try await Task.detached(priority: .userInitiated) {
                try svc.activateCodexDefaultProvider(enabled: enabled, model: model, models: liveModels)
            }.value
            showBanner(message)
            lastError = nil
            lastErrorWasTelemetry = false
            lastErrorRequiresSettings = false
            await refreshClientConnections()
        } catch {
            lastError = error.localizedDescription
            lastErrorWasTelemetry = false
        }
    }

    public func removeClientConfig(_ client: ConnectClientID) async {
        guard !mutatingConnectClients.contains(client) else { return }
        mutatingConnectClients.insert(client)
        defer { mutatingConnectClients.remove(client) }

        let svc = clientConnectService
        let baseURL = gatewayBaseURL
        do {
            let message = try await Task.detached(priority: .userInitiated) {
                try svc.remove(client: client, baseURL: baseURL)
            }.value
            lastBanner = message
            lastError = nil
            lastErrorWasTelemetry = false
            lastErrorRequiresSettings = false
            await refreshClientConnections()
        } catch {
            lastError = error.localizedDescription
            lastErrorWasTelemetry = false
        }
    }

    public func sanitizedDiagnosticsReport() -> String {
        let osVer = ProcessInfo.processInfo.operatingSystemVersionString
        #if arch(arm64)
        let arch = "arm64"
        #elseif arch(x86_64)
        let arch = "x86_64"
        #else
        let arch = "unknown"
        #endif
        let appVer = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev"
        let hostPort: String = {
            guard let url = URL(string: gatewayBaseURL), let host = url.host else { return "invalid" }
            let port = url.port.map { ":\($0)" } ?? ""
            return ClientConnectService.isLoopbackGatewayURL(gatewayBaseURL) ? "\(host)\(port)" : "<custom-host>\(port)"
        }()
        let gwVer = health?.version ?? "offline"
        let tier = health?.accountTier ?? "unknown"
        let authStatus = health?.authStatus ?? "unknown"
        let active = health?.concurrency.active ?? 0
        let queued = health?.concurrency.queued ?? 0
        let maxConc = health?.concurrency.max ?? 0
        let approverVer = health?.macAppApproverVersion ?? "unknown"
        let axGranted = permissions?.accessibilityTrusted ?? false
        let fdaGranted = permissions?.chromeCookiesReadable ?? false

        return """
        ### Gemini Web Studio Diagnostics (Sanitized)
        - **macOS**: \(osVer) (`\(arch)`)
        - **Studio**: v\(appVer)
        - **Gateway**: `\(hostPort)` | online=\(isGatewayOnline) | version=\(gwVer) | tier=\(tier) | auth=\(authStatus)
        - **Concurrency**: active=\(active), queued=\(queued), max=\(maxConc) | lan_sharing=\(lanSharingEnabled)
        - **Approver**: version=\(approverVer) | studio_host=\(isApproverUsingStudioHost)
        - **Permissions**: accessibility=\(axGranted), full_disk_access=\(fdaGranted)
        """
    }
}
