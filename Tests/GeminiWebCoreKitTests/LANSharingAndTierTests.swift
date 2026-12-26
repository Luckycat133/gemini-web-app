import Foundation
import Testing
@testable import GeminiWebCoreKit

struct LANSharingAndTierTests {
    private func makeTempPlist() throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("gemini-lan-test-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let plistURL = dir.appendingPathComponent("com.gemini-web-mcp.gateway.plist")
        let initial: [String: Any] = [
            "Label": "com.gemini-web-mcp.gateway",
            "ProgramArguments": ["/usr/local/bin/gemini-web-gateway", "--host", "127.0.0.1", "--port", "18090"],
            "EnvironmentVariables": ["EXISTING_FLAG": "keep"],
        ]
        let data = try PropertyListSerialization.data(fromPropertyList: initial, format: .xml, options: 0)
        try data.write(to: plistURL)
        return plistURL
    }

    @Test
    func lanSharingToggleUpdatesHostGeneratesKeyAndPreservesEnv() async throws {
        let plistURL = try makeTempPlist()
        defer { try? FileManager.default.removeItem(at: plistURL.deletingLastPathComponent()) }

        actor Recorder {
            var cmds: [[String]] = []
            func add(_ args: [String]) { cmds.append(args) }
            func snapshot() -> [[String]] { cmds }
        }
        let rec = Recorder()
        let svc = LANSharingService(plistURL: plistURL, uid: 501) { _, args in
            await rec.add(args)
            return (0, "")
        }

        let before = svc.status()
        #expect(before.enabled == false)
        #expect(before.bindHost == "127.0.0.1")

        let enabled = try await svc.setLANSharing(enabled: true, customAPIKey: nil, requireAPIKey: true, restartAgent: true)
        #expect(enabled.enabled == true)
        #expect(enabled.bindHost == "0.0.0.0")
        #expect(enabled.generatedNewKey == true)
        #expect(enabled.apiKey.count == 32)

        let reloaded = svc.status()
        #expect(reloaded.enabled == true)
        #expect(reloaded.apiKey == enabled.apiKey)

        let cmds = await rec.snapshot()
        #expect(cmds.contains { $0.first == "bootout" })
        #expect(cmds.contains { $0.first == "bootstrap" })

        // Disabling switches back to 127.0.0.1 while preserving existing key and custom env vars.
        let disabled = try await svc.setLANSharing(enabled: false, restartAgent: false)
        #expect(disabled.enabled == false)
        #expect(disabled.bindHost == "127.0.0.1")
        #expect(disabled.apiKey == enabled.apiKey)

        let raw = try Data(contentsOf: plistURL)
        let dict = try #require(PropertyListSerialization.propertyList(from: raw, format: nil) as? [String: Any])
        let env = try #require(dict["EnvironmentVariables"] as? [String: String])
        #expect(env["EXISTING_FLAG"] == "keep")
        #expect(env["GEMINI_GATEWAY_API_KEY"] == enabled.apiKey)

        let attrs = try FileManager.default.attributesOfItem(atPath: plistURL.path)
        let perms = (attrs[.posixPermissions] as? NSNumber)?.intValue
        #expect(perms == 0o600)
    }

    @Test
    @MainActor
    func connectEndpointSummaryFiltersModelsByAccountTier() throws {
        let store = AppStore(userDefaults: UserDefaults(suiteName: "lan-tier-test-\(UUID().uuidString)")!)
        store.selectedConnectModel = "gemini-4-carbon"

        func makeHealth(tier: String) throws -> GatewayHealth {
            let json = """
            {
              "status":"ok","service":"gemini-web-api","version":"0.1.37","account_tier":"\(tier)",
              "client_initialized":true,"auth_status":"ready","auth_reason":null,
              "web_task_approvals_enabled":true,"task_approval_watcher_running":true,"task_prefer_conversation_allow":true,
              "mac_app_approvals_enabled":false,"chat_only":true,"automatic_transport_fallback":false,"temporary_chat":true,
              "process_session_models":["auto","helium","neon","carbon"],"process_session_max_prompt_bytes":700000,
              "process_session_cooldowns":{},"auth_required":false,"prompt_cache_ttl_seconds":3600,
              "sticky_sessions":0,"sticky_chats":0,"sticky_hits":0,"sticky_misses":0,
              "concurrency":{"max":6,"active":0,"queued":0,"rejected":0}
            }
            """
            return try JSONDecoder().decode(GatewayHealth.self, from: Data(json.utf8))
        }

        store.health = try makeHealth(tier: "free")
        #expect(store.connectEndpointSummary.models == ["gemini-4-auto"])
        #expect(store.effectiveConnectModel == "gemini-4-auto")

        store.health = try makeHealth(tier: "pro")
        #expect(store.connectEndpointSummary.models == ["gemini-4-auto", "gemini-4-helium", "gemini-4-neon"])
        #expect(store.effectiveConnectModel == "gemini-4-auto")

        store.health = try makeHealth(tier: "ultra")
        #expect(store.connectEndpointSummary.models == ClientConnectService.defaultModels)
        #expect(store.effectiveConnectModel == "gemini-4-carbon")
    }

    @Test
    @MainActor
    func sanitizedDiagnosticsReportRedactsCustomHostAndNeverLeaksAPIKey() throws {
        let store = AppStore(userDefaults: UserDefaults(suiteName: "diag-test-\(UUID().uuidString)")!)
        store.apiKey = "super-secret-api-key-999"
        store.gatewayBaseURL = "http://my-private-mac.local:18090"
        let json = """
        {
          "status":"ok","service":"gemini-web-api","version":"0.1.37","account_tier":"pro",
          "client_initialized":true,"auth_status":"ready","auth_reason":null,
          "web_task_approvals_enabled":true,"task_approval_watcher_running":true,"task_prefer_conversation_allow":true,
          "mac_app_approvals_enabled":false,"chat_only":true,"automatic_transport_fallback":false,"temporary_chat":true,
          "process_session_models":["auto","helium","neon"],"process_session_max_prompt_bytes":700000,
          "process_session_cooldowns":{},"auth_required":false,"prompt_cache_ttl_seconds":3600,
          "sticky_sessions":0,"sticky_chats":0,"sticky_hits":0,"sticky_misses":0,
          "concurrency":{"max":6,"active":1,"queued":0,"rejected":0}
        }
        """
        store.health = try JSONDecoder().decode(GatewayHealth.self, from: Data(json.utf8))

        let report = store.sanitizedDiagnosticsReport()
        #expect(report.contains("Gemini Web Studio Diagnostics"))
        #expect(report.contains("<custom-host>:18090"))
        #expect(report.contains("version=0.1.37"))
        #expect(report.contains("tier=pro"))
        #expect(!report.contains("super-secret-api-key-999"))
        #expect(!report.contains("my-private-mac.local"))

        store.gatewayBaseURL = "http://127.0.0.1:18090"
        #expect(store.sanitizedDiagnosticsReport().contains("`127.0.0.1:18090`"))
    }

    @Test
    func usageCountersAndRequestRecordDecodeOptionalTTFTFields() throws {
        let withTTFT = """
        {
          "requests_total":10,"requests_ok":10,"requests_failed":0,
          "sticky_hits":4,"sticky_misses":6,"tool_calls_total":3,
          "input_tokens_est":1000,"output_tokens_est":200,"cached_tokens_est":400,
          "total_elapsed_ms":12000,"avg_latency_ms":1200,"avg_ttft_ms":850
        }
        """
        let decodedWith = try JSONDecoder().decode(UsageCounters.self, from: Data(withTTFT.utf8))
        #expect(decodedWith.avgTtftMs == 850)

        let withoutTTFT = """
        {
          "requests_total":1,"requests_ok":1,"requests_failed":0,
          "sticky_hits":0,"sticky_misses":1,"tool_calls_total":0,
          "input_tokens_est":10,"output_tokens_est":5,"cached_tokens_est":0,
          "total_elapsed_ms":500,"avg_latency_ms":500
        }
        """
        let decodedWithout = try JSONDecoder().decode(UsageCounters.self, from: Data(withoutTTFT.utf8))
        #expect(decodedWithout.avgTtftMs == nil)

        let reqWithTTFT = """
        {
          "id":"req_1","timestamp":1700000000.0,"endpoint":"/v1/responses",
          "model":"helium","thinking_level":"low","transport":"process_session",
          "temporary":true,"sticky_hit":true,"tools_count":2,"tool_calls_count":1,
          "input_tokens_est":500,"output_tokens_est":120,"cached_tokens_est":300,
          "wait_ms":0,"elapsed_ms":2100,"ttft_ms":740,"status":"ok"
        }
        """
        let reqDecoded = try JSONDecoder().decode(GatewayRequestRecord.self, from: Data(reqWithTTFT.utf8))
        #expect(reqDecoded.ttftMs == 740)
    }
}
