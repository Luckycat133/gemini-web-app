import Foundation

@MainActor
extension AppStore {
    public var connectEndpointSummary: GatewayEndpointSummary {
        let liveModels: [String]
        if let psModels = health?.processSessionModels, !psModels.isEmpty {
            let mapped = psModels.map { raw -> String in
                let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
                return trimmed.hasPrefix("gemini-") ? trimmed : "gemini-4-\(trimmed)"
            }
            // Keep canonical defaultModels visible even if GEMINI_PROCESS_SESSION_MODELS narrows PS transport.
            let extra = mapped.filter { !ClientConnectService.defaultModels.contains($0) }
            liveModels = ClientConnectService.defaultModels + extra
        } else {
            liveModels = []
        }
        return clientConnectService.endpointSummary(
            baseURL: gatewayBaseURL,
            apiKey: apiKey,
            liveModels: liveModels
        )
    }

    public func curlResponsesTestCommand() -> String {
        clientConnectService.curlResponsesTestCommand(
            baseURL: gatewayBaseURL,
            apiKey: apiKey,
            model: selectedConnectModel
        )
    }

    public func refreshClientConnections() async {
        connectRefreshGeneration &+= 1
        let gen = connectRefreshGeneration
        let svc = clientConnectService
        let baseURL = gatewayBaseURL
        let key = apiKey
        let model = selectedConnectModel
        let statuses = await Task.detached(priority: .utility) {
            svc.detectAll(baseURL: baseURL, apiKey: key, selectedModel: model)
        }.value
        guard gen == connectRefreshGeneration else { return }
        clientConnections = statuses
    }

    public func configureClient(_ client: ConnectClientID) async {
        guard !mutatingConnectClients.contains(client) else { return }
        mutatingConnectClients.insert(client)
        defer { mutatingConnectClients.remove(client) }

        let svc = clientConnectService
        let baseURL = gatewayBaseURL
        let key = apiKey
        let model = selectedConnectModel
        do {
            let message = try await Task.detached(priority: .userInitiated) {
                try svc.configure(client: client, baseURL: baseURL, apiKey: key, selectedModel: model)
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
}
