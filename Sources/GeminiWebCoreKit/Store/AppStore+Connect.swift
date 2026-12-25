import Foundation

@MainActor
extension AppStore {
    public var connectEndpointSummary: GatewayEndpointSummary {
        clientConnectService.endpointSummary(
            baseURL: gatewayBaseURL,
            apiKey: apiKey,
            liveModels: []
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
        let svc = clientConnectService
        let baseURL = gatewayBaseURL
        let key = apiKey
        let model = selectedConnectModel
        let statuses = await Task.detached(priority: .utility) {
            svc.detectAll(baseURL: baseURL, apiKey: key, selectedModel: model)
        }.value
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
        do {
            let message = try await Task.detached(priority: .userInitiated) {
                try svc.remove(client: client)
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
