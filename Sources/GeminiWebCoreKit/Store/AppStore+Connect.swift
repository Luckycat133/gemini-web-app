import Foundation

@MainActor
extension AppStore {
    public var connectEndpointSummary: GatewayEndpointSummary {
        let baseModels: [String] = switch health?.accountTier?.lowercased() {
        case "free": ["gemini-4-auto"]
        case "plus": ["gemini-4-auto", "gemini-4-helium"]
        case "pro": ["gemini-4-auto", "gemini-4-helium", "gemini-4-neon"]
        default: ClientConnectService.defaultModels
        }
        let models: [String]
        if let psModels = health?.processSessionModels, !psModels.isEmpty {
            let mapped = psModels.map { raw -> String in
                let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
                return trimmed.hasPrefix("gemini-") ? trimmed : "gemini-4-\(trimmed)"
            }
            models = baseModels + mapped.filter { !baseModels.contains($0) && !ClientConnectService.defaultModels.contains($0) }
        } else {
            models = baseModels
        }
        return clientConnectService.endpointSummary(baseURL: gatewayBaseURL, apiKey: apiKey, liveModels: models)
    }

    public var effectiveConnectModel: String {
        let available = connectEndpointSummary.models
        return available.contains(selectedConnectModel) ? selectedConnectModel : (available.first ?? selectedConnectModel)
    }

    public func curlResponsesTestCommand() -> String {
        clientConnectService.curlResponsesTestCommand(baseURL: gatewayBaseURL, apiKey: apiKey, model: effectiveConnectModel)
    }

    public func runEndpointPreflight() async {
        guard !isRunningPreflight else { return }
        let gen = connectionGeneration
        guard let url = Self.validatedGatewayURL(gatewayBaseURL) else {
            setActionError(invalidGatewayURLMessage(lang: currentLanguage()), requiresSettings: true)
            return
        }
        isRunningPreflight = true
        defer { isRunningPreflight = false }
        let report = await EndpointPreflightService(urlSession: urlSession).run(baseURL: url, apiKey: apiKey)
        guard gen == connectionGeneration else { return }
        endpointPreflight = report
    }

    public func refreshClientConnections() async {
        connectRefreshGeneration &+= 1
        let gen = connectRefreshGeneration
        let svc = clientConnectService
        let lanSvc = LANSharingService()
        let (baseURL, key, model) = (gatewayBaseURL, apiKey, effectiveConnectModel)
        let (statuses, lanStatus) = await Task.detached(priority: .utility) {
            (svc.detectAll(baseURL: baseURL, apiKey: key, selectedModel: model), lanSvc.status())
        }.value
        guard gen == connectRefreshGeneration else { return }
        clientConnections = statuses
        lanSharingEnabled = lanStatus.enabled
        lanSharingURL = lanStatus.shareBaseURL
    }

    public func remoteSyncBundle() -> RemoteSyncBundle {
        clientConnectService.remoteSyncBundle(targetBaseURL: lanSharingURL ?? gatewayBaseURL, apiKey: apiKey, model: effectiveConnectModel)
    }

    public func setLANSharing(enabled: Bool, customAPIKey: String? = nil, requireAPIKey: Bool = false) async {
        guard !lanSharingBusy else { return }
        lanSharingBusy = true
        defer { lanSharingBusy = false }
        do {
            let status = try await LANSharingService().setLANSharing(enabled: enabled, customAPIKey: customAPIKey, requireAPIKey: requireAPIKey)
            lanSharingEnabled = status.enabled
            lanSharingURL = status.shareBaseURL
            if ClientConnectService.isLoopbackGatewayURL(gatewayBaseURL) || (status.generatedNewKey && !status.apiKey.isEmpty) {
                apiKey = status.apiKey
            }
            await refreshClientConnections()
            await refreshAll()
        } catch {
            setActionError(error.localizedDescription)
        }
    }

    private func withConnectMutation(
        _ client: ConnectClientID,
        autoDismiss: Bool = true,
        _ work: @escaping @Sendable () throws -> String
    ) async {
        guard !mutatingConnectClients.contains(client) else { return }
        mutatingConnectClients.insert(client)
        defer { mutatingConnectClients.remove(client) }
        do {
            let message = try await Task.detached(priority: .userInitiated, operation: work).value
            setActionSuccess(message, autoDismiss: autoDismiss)
            await refreshClientConnections()
        } catch {
            setActionError(error.localizedDescription)
        }
    }

    public func configureClient(_ client: ConnectClientID, activateAsDefault: Bool = false) async {
        let (svc, baseURL, key, model, liveModels) = (clientConnectService, gatewayBaseURL, apiKey, effectiveConnectModel, connectEndpointSummary.models)
        await withConnectMutation(client) {
            try svc.configure(client: client, baseURL: baseURL, apiKey: key, selectedModel: model, activateAsDefault: activateAsDefault, models: liveModels)
        }
    }

    public func setCodexDefaultProvider(enabled: Bool) async {
        let (svc, model, liveModels) = (clientConnectService, effectiveConnectModel, connectEndpointSummary.models)
        await withConnectMutation(.codex) {
            try svc.activateCodexDefaultProvider(enabled: enabled, model: model, models: liveModels)
        }
    }

    public func removeClientConfig(_ client: ConnectClientID) async {
        let (svc, baseURL) = (clientConnectService, gatewayBaseURL)
        await withConnectMutation(client, autoDismiss: false) {
            try svc.remove(client: client, baseURL: baseURL)
        }
    }

    public func sanitizedDiagnosticsReport() -> String {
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
        return """
        ### Gemini Web Studio Diagnostics (Sanitized)
        - **macOS**: \(ProcessInfo.processInfo.operatingSystemVersionString) (`\(arch)`)
        - **Studio**: v\(appVer)
        - **Gateway**: `\(hostPort)` | online=\(isGatewayOnline) | version=\(health?.version ?? "offline") | tier=\(health?.accountTier ?? "unknown") | auth=\(health?.authStatus ?? "unknown")
        - **Concurrency**: active=\(health?.concurrency.active ?? 0), queued=\(health?.concurrency.queued ?? 0), max=\(health?.concurrency.max ?? 0) | lan_sharing=\(lanSharingEnabled)
        - **Approver**: version=\(health?.macAppApproverVersion ?? "unknown") | studio_host=\(isApproverUsingStudioHost)
        - **Permissions**: accessibility=\(permissions?.accessibilityTrusted ?? false), full_disk_access=\(permissions?.chromeCookiesReadable ?? false)
        """
    }
}
