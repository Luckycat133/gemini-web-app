import Foundation
import XCTest
@testable import GeminiWebCoreKit

final class MenuBarStatusHelperTests: XCTestCase {
    private func makeHealth(
        status: String = "ok",
        authStatus: String = "ready",
        active: Int = 0,
        queued: Int = 0,
        degradedReasons: [String]? = []
    ) throws -> GatewayHealth {
        let reasonsJSON: String = {
            guard let degradedReasons else { return "null" }
            let encoded = degradedReasons.map { "\"\($0)\"" }.joined(separator: ",")
            return "[\(encoded)]"
        }()
        let json = """
        {
          "status": "\(status)",
          "service": "gemini-web-api",
          "version": "0.1.26",
          "client_initialized": true,
          "auth_status": "\(authStatus)",
          "auth_reason": null,
          "web_task_approvals_enabled": true,
          "task_approval_watcher_running": true,
          "task_prefer_conversation_allow": true,
          "mac_app_approvals_enabled": false,
          "chat_only": true,
          "automatic_transport_fallback": false,
          "temporary_chat": true,
          "process_session_models": ["auto", "carbon", "helium", "neon"],
          "process_session_max_prompt_bytes": 700000,
          "process_session_cooldowns": {},
          "auth_required": false,
          "prompt_cache_ttl_seconds": 3600,
          "sticky_sessions": 0,
          "sticky_chats": 0,
          "sticky_hits": 0,
          "sticky_misses": 0,
          "concurrency": {"max": 6, "active": \(active), "queued": \(queued), "max_queue": null, "rejected": 0},
          "degraded_reasons": \(reasonsJSON)
        }
        """
        return try JSONDecoder().decode(GatewayHealth.self, from: Data(json.utf8))
    }

    func testOfflineState() throws {
        let health = try makeHealth(active: 2, queued: 1)
        let summary = MenuBarStatusSummary.evaluate(isGatewayOnline: false, health: health, queue: nil)
        XCTAssertEqual(summary.iconState, .offline)
        XCTAssertNil(summary.badgeLabel)
        XCTAssertEqual(summary.activeCount, 0)
        XCTAssertEqual(summary.queuedCount, 0)
        XCTAssertFalse(summary.authNeedsAttention)
    }

    func testOnlineIdleState() throws {
        let health = try makeHealth()
        let summary = MenuBarStatusSummary.evaluate(isGatewayOnline: true, health: health, queue: nil)
        XCTAssertEqual(summary.iconState, .onlineIdle)
        XCTAssertNil(summary.badgeLabel)
        XCTAssertFalse(summary.authNeedsAttention)
    }

    func testOnlineBusyBadgeFormatting() throws {
        let health = try makeHealth(active: 2, queued: 0)
        let activeOnly = MenuBarStatusSummary.evaluate(isGatewayOnline: true, health: health, queue: nil)
        XCTAssertEqual(activeOnly.iconState, .onlineBusy)
        XCTAssertEqual(activeOnly.badgeLabel, "2")

        let queue = GatewayQueueSnapshot(
            concurrency: ConcurrencySnapshot(max: 6, active: 3, queued: 2, maxQueue: nil, rejected: 0),
            running: [],
            queued: []
        )
        let activeAndQueued = MenuBarStatusSummary.evaluate(isGatewayOnline: true, health: health, queue: queue)
        XCTAssertEqual(activeAndQueued.iconState, .onlineBusy)
        XCTAssertEqual(activeAndQueued.badgeLabel, "3·2")
        XCTAssertEqual(activeAndQueued.activeCount, 3)
        XCTAssertEqual(activeAndQueued.queuedCount, 2)
    }

    func testDegradedFromGatewayReasonsAndExpiredAuth() throws {
        let slowHealth = try makeHealth(status: "degraded", degradedReasons: ["request_slow"])
        let slowSummary = MenuBarStatusSummary.evaluate(isGatewayOnline: true, health: slowHealth, queue: nil)
        XCTAssertEqual(slowSummary.iconState, .degraded)
        XCTAssertFalse(slowSummary.authNeedsAttention)

        let expiredHealth = try makeHealth(status: "ok", authStatus: "expired", degradedReasons: [])
        let expiredSummary = MenuBarStatusSummary.evaluate(isGatewayOnline: true, health: expiredHealth, queue: nil)
        XCTAssertEqual(expiredSummary.iconState, .degraded)
        XCTAssertTrue(expiredSummary.authNeedsAttention)
    }

    func testNegativeCountsAndDegradedBadge() throws {
        let healthJSON = """
        {
          "status": "degraded",
          "service": "gemini-web-api",
          "version": "0.1.22",
          "client_initialized": true,
          "auth_status": "expired",
          "web_task_approvals_enabled": false,
          "task_approval_watcher_running": false,
          "task_prefer_conversation_allow": true,
          "mac_app_approvals_enabled": false,
          "chat_only": false,
          "automatic_transport_fallback": true,
          "temporary_chat": false,
          "process_session_models": [],
          "process_session_max_prompt_bytes": 65536,
          "process_session_cooldowns": {},
          "auth_required": false,
          "prompt_cache_ttl_seconds": 300,
          "sticky_sessions": 0,
          "sticky_chats": 0,
          "sticky_hits": 0,
          "sticky_misses": 0,
          "concurrency": {"max": 4, "active": 2, "queued": 3, "rejected": 0}
        }
        """.data(using: .utf8)!
        let decoder = JSONDecoder()
        let health = try decoder.decode(GatewayHealth.self, from: healthJSON)
        let degradedBusy = MenuBarStatusSummary.evaluate(isGatewayOnline: true, health: health, queue: nil)
        XCTAssertEqual(degradedBusy.iconState, .degraded)
        XCTAssertTrue(degradedBusy.authNeedsAttention)
        XCTAssertEqual(degradedBusy.badgeLabel, "2·3")

        let queueJSON = """
        {
          "concurrency": {"max": 4, "active": -1, "queued": 0, "rejected": 0},
          "running": [],
          "queued": []
        }
        """.data(using: .utf8)!
        let queueNegative = try decoder.decode(GatewayQueueSnapshot.self, from: queueJSON)
        let onlineIdle = MenuBarStatusSummary.evaluate(isGatewayOnline: true, health: nil, queue: queueNegative)
        XCTAssertEqual(onlineIdle.iconState, .onlineIdle)
        XCTAssertEqual(onlineIdle.activeCount, 0)
        XCTAssertEqual(onlineIdle.queuedCount, 0)
        XCTAssertNil(onlineIdle.badgeLabel)
    }
}
