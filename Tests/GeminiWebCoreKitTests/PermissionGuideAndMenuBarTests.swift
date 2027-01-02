import CoreGraphics
import Foundation
import Testing
@testable import GeminiWebCoreKit

struct PermissionGuideAndMenuBarTests {
    @Test
    func targetOrderingFrameSideDockAndStageClassification() {
        let small = PermissionGuideWindow(id: 101, frame: CGRect(x: 50, y: 50, width: 320, height: 240))
        let large = PermissionGuideWindow(id: 102, frame: CGRect(x: 200, y: 120, width: 780, height: 640))
        let medium = PermissionGuideWindow(id: 103, frame: CGRect(x: 100, y: 80, width: 500, height: 400))
        #expect(PermissionGuidePlacement.target(in: [small, large, medium], pinned: nil) == large)
        #expect(PermissionGuidePlacement.target(in: [small, large, medium], pinned: small.id) == small)
        #expect(PermissionGuidePlacement.target(in: [small, large, medium], pinned: 999) == nil)
        #expect(PermissionGuidePlacement.target(in: [], pinned: nil) == nil)

        #expect(!PermissionGuidePlacement.needsOrdering(guide: 10, above: 20, frontToBack: [10, 20, 30]))
        #expect(!PermissionGuidePlacement.needsOrdering(guide: 10, above: 20, frontToBack: [5, 10, 20, 30]))
        #expect(PermissionGuidePlacement.needsOrdering(guide: 10, above: 20, frontToBack: [10, 15, 20]))
        #expect(PermissionGuidePlacement.needsOrdering(guide: 10, above: 20, frontToBack: [20, 10]))
        #expect(PermissionGuidePlacement.needsOrdering(guide: 10, above: 20, frontToBack: [20, 30]))
        #expect(!PermissionGuidePlacement.needsOrdering(guide: 10, above: 20, frontToBack: [10, 30]))

        let visible = CGRect(x: 0, y: 0, width: 1440, height: 900)
        let size = CGSize(width: 560, height: 126)
        let normal = PermissionGuidePlacement.frame(settings: CGRect(x: 300, y: 150, width: 700, height: 600), visible: visible, size: size)
        #expect(abs(normal.origin.x - 370) < 0.01 && abs(normal.origin.y - 158) < 0.01 && normal.size == size)
        let bl = PermissionGuidePlacement.frame(settings: CGRect(x: -100, y: -40, width: 300, height: 400), visible: visible, size: size)
        #expect(abs(bl.minX - 12) < 0.01 && abs(bl.minY - 12) < 0.01)
        let tr = PermissionGuidePlacement.frame(settings: CGRect(x: 1300, y: 860, width: 400, height: 400), visible: visible, size: size)
        #expect(abs(tr.maxX - 1428) < 0.01 && abs(tr.maxY - 888) < 0.01)
        let shrunk = PermissionGuidePlacement.frame(settings: nil, visible: CGRect(x: 100, y: 50, width: 400, height: 100), size: size)
        #expect(abs(shrunk.width - 376) < 0.01 && abs(shrunk.height - 76) < 0.01)

        let dockSize = CGSize(width: 324, height: 156)
        let sCenter = CGRect(x: 300, y: 150, width: 700, height: 600)
        let right = PermissionGuidePlacement.sideDockedFrame(settings: sCenter, visible: visible, size: dockSize)
        #expect(right.dockSide == "right" && !right.frame.intersects(sCenter))
        let sRight = CGRect(x: 720, y: 150, width: 700, height: 600)
        let left = PermissionGuidePlacement.sideDockedFrame(settings: sRight, visible: visible, size: dockSize)
        #expect(left.dockSide == "left" && !left.frame.intersects(sRight))

        for title in ["隐私与安全", "Privacy & Security", "Privacy and Security"] {
            #expect(PermissionGuidePlacement.stage(for: .fullDiskAccess, settingsWindowTitle: title) == .navigateToSubpane)
        }
        for (kind, title) in [(PermissionGuideKind.fullDiskAccess, "完全磁盘访问权限" as String?), (.fullDiskAccess, "Full Disk Access"), (.fullDiskAccess, nil), (.accessibility, "隐私与安全"), (.automation, "Privacy & Security")] {
            #expect(PermissionGuidePlacement.stage(for: kind, settingsWindowTitle: title) == .readyToDrop)
        }
    }

    @Test
    func menuBarStatusSummaryStatesBadgesAndNegativeClamping() throws {
        func health(status: String = "ok", auth: String = "ready", active: Int = 0, queued: Int = 0, reasons: [String]? = []) throws -> GatewayHealth {
            try JSONDecoder().decode(GatewayHealth.self, from: Data(TestHelpers.healthJSON(status: status, authStatus: auth, active: active, queued: queued, maxConc: 6, degradedReasons: reasons).utf8))
        }

        let off = MenuBarStatusSummary.evaluate(isGatewayOnline: false, health: try health(active: 2, queued: 1), queue: nil)
        #expect(off.iconState == .offline && off.badgeLabel == nil && off.activeCount == 0 && !off.authNeedsAttention)

        let idle = MenuBarStatusSummary.evaluate(isGatewayOnline: true, health: try health(), queue: nil)
        #expect(idle.iconState == .onlineIdle && idle.badgeLabel == nil)

        let busy = MenuBarStatusSummary.evaluate(isGatewayOnline: true, health: try health(active: 2), queue: nil)
        #expect(busy.iconState == .onlineBusy && busy.badgeLabel == "2")

        let q = GatewayQueueSnapshot(concurrency: ConcurrencySnapshot(max: 6, active: 3, queued: 2, maxQueue: nil, rejected: 0), running: [], queued: [])
        let busyQ = MenuBarStatusSummary.evaluate(isGatewayOnline: true, health: try health(), queue: q)
        #expect(busyQ.iconState == .onlineBusy && busyQ.badgeLabel == "3·2" && busyQ.activeCount == 3 && busyQ.queuedCount == 2)

        let slow = MenuBarStatusSummary.evaluate(isGatewayOnline: true, health: try health(status: "degraded", reasons: ["request_slow"]), queue: nil)
        #expect(slow.iconState == .degraded && !slow.authNeedsAttention)

        let expired = MenuBarStatusSummary.evaluate(isGatewayOnline: true, health: try health(status: "degraded", auth: "expired", active: 2, queued: 3), queue: nil)
        #expect(expired.iconState == .degraded && expired.authNeedsAttention && expired.badgeLabel == "2·3")

        let negQ = try JSONDecoder().decode(GatewayQueueSnapshot.self, from: Data(#"{"concurrency":{"max":4,"active":-1,"queued":0,"rejected":0},"running":[],"queued":[]}"#.utf8))
        let clamped = MenuBarStatusSummary.evaluate(isGatewayOnline: true, health: nil, queue: negQ)
        #expect(clamped.iconState == .onlineIdle && clamped.activeCount == 0 && clamped.badgeLabel == nil)
    }
}
