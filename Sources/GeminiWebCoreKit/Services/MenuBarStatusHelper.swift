import Foundation

public enum MenuBarIconState: Equatable, Hashable, Sendable {
    case offline
    case degraded
    case onlineIdle
    case onlineBusy
}

public struct MenuBarStatusSummary: Equatable, Sendable {
    public let iconState: MenuBarIconState
    public let activeCount: Int
    public let queuedCount: Int
    public let badgeLabel: String?
    public let authNeedsAttention: Bool

    public init(iconState: MenuBarIconState, activeCount: Int, queuedCount: Int, badgeLabel: String?, authNeedsAttention: Bool) {
        self.iconState = iconState
        self.activeCount = activeCount
        self.queuedCount = queuedCount
        self.badgeLabel = badgeLabel
        self.authNeedsAttention = authNeedsAttention
    }

    public static func evaluate(
        isGatewayOnline: Bool,
        health: GatewayHealth?,
        queue: GatewayQueueSnapshot?
    ) -> MenuBarStatusSummary {
        guard isGatewayOnline else {
            return MenuBarStatusSummary(iconState: .offline, activeCount: 0, queuedCount: 0, badgeLabel: nil, authNeedsAttention: false)
        }
        let conc = queue?.concurrency ?? health?.concurrency
        let active = max(0, conc?.active ?? 0)
        let queued = max(0, conc?.queued ?? 0)
        let rawAuth = health?.authStatus.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() ?? ""
        let authBad = !rawAuth.isEmpty && rawAuth != "ok" && rawAuth != "ready"
        let busy = active + queued > 0
        let badge = busy ? formatBusyBadge(active: active, queued: queued) : nil

        if health?.isDegraded == true || authBad {
            return MenuBarStatusSummary(iconState: .degraded, activeCount: active, queuedCount: queued, badgeLabel: badge, authNeedsAttention: authBad)
        }
        return MenuBarStatusSummary(iconState: busy ? .onlineBusy : .onlineIdle, activeCount: busy ? active : 0, queuedCount: busy ? queued : 0, badgeLabel: badge, authNeedsAttention: false)
    }

    public static func formatBusyBadge(active: Int, queued: Int) -> String {
        queued > 0 ? "\(active)·\(queued)" : "\(active)"
    }
}
