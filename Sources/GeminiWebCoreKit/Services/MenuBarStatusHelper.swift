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

    public init(
        iconState: MenuBarIconState,
        activeCount: Int,
        queuedCount: Int,
        badgeLabel: String?,
        authNeedsAttention: Bool
    ) {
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
        let conc = queue?.concurrency ?? health?.concurrency
        let active = max(0, conc?.active ?? 0)
        let queued = max(0, conc?.queued ?? 0)

        guard isGatewayOnline else {
            return MenuBarStatusSummary(
                iconState: .offline,
                activeCount: 0,
                queuedCount: 0,
                badgeLabel: nil,
                authNeedsAttention: false
            )
        }

        let authBad: Bool = {
            guard let raw = health?.authStatus.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
                  !raw.isEmpty
            else { return false }
            return raw != "ok" && raw != "ready"
        }()

        let isDegraded = (health?.isDegraded == true) || authBad
        if isDegraded {
            let label: String? = (active + queued > 0) ? Self.formatBusyBadge(active: active, queued: queued) : nil
            return MenuBarStatusSummary(
                iconState: .degraded,
                activeCount: active,
                queuedCount: queued,
                badgeLabel: label,
                authNeedsAttention: authBad
            )
        }

        if active + queued > 0 {
            return MenuBarStatusSummary(
                iconState: .onlineBusy,
                activeCount: active,
                queuedCount: queued,
                badgeLabel: Self.formatBusyBadge(active: active, queued: queued),
                authNeedsAttention: false
            )
        }

        return MenuBarStatusSummary(
            iconState: .onlineIdle,
            activeCount: 0,
            queuedCount: 0,
            badgeLabel: nil,
            authNeedsAttention: false
        )
    }

    public static func formatBusyBadge(active: Int, queued: Int) -> String {
        if queued > 0 {
            return "\(active)·\(queued)"
        }
        return "\(active)"
    }
}
