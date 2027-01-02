import Foundation

public enum PreflightStatus: String, Sendable, Equatable, Codable {
    case ok
    case degraded
    case authError = "auth_error"
    case unreachable

    var severityRank: Int {
        switch self {
        case .ok: return 0
        case .degraded: return 1
        case .authError: return 2
        case .unreachable: return 3
        }
    }
}

public struct EndpointPreflightItem: Identifiable, Sendable, Equatable {
    public let id: String
    public let path: String
    public let status: PreflightStatus
    public let latencyMs: Int
    public let detail: String

    public init(
        id: String,
        path: String,
        status: PreflightStatus,
        latencyMs: Int,
        detail: String
    ) {
        self.id = id
        self.path = path
        self.status = status
        self.latencyMs = latencyMs
        self.detail = detail
    }
}

public struct EndpointPreflightReport: Sendable, Equatable {
    public let overallStatus: PreflightStatus
    public let items: [EndpointPreflightItem]
    public let checkedAt: Date

    public init(
        overallStatus: PreflightStatus,
        items: [EndpointPreflightItem],
        checkedAt: Date = Date()
    ) {
        self.overallStatus = overallStatus
        self.items = items
        self.checkedAt = checkedAt
    }
}
