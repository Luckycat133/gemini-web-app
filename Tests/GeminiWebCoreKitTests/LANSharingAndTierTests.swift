import Foundation
import Testing
@testable import GeminiWebCoreKit

struct LANSharingAndTierTests {
    @Test
    func lanSharingToggleUpdatesHostGeneratesKeyAndPreservesEnv() async throws {
        let dir = try TestHelpers.makeTempDir("lan-test")
        defer { try? FileManager.default.removeItem(at: dir) }
        let plistURL = dir.appendingPathComponent("com.gemini-web-mcp.gateway.plist")
        try TestHelpers.writePlist([
            "Label": "com.gemini-web-mcp.gateway",
            "ProgramArguments": ["/usr/local/bin/gemini-web-gateway", "--host", "127.0.0.1", "--port", "18090"],
            "EnvironmentVariables": ["EXISTING_FLAG": "keep"],
        ], to: plistURL)

        let cmds = LockedBox<[[String]]>([])
        let svc = LANSharingService(plistURL: plistURL, uid: 501) { _, args in cmds.withLock { $0.append(args) }; return (0, "") }
        #expect(!svc.status().enabled && svc.status().bindHost == "127.0.0.1")

        let enabled = try await svc.setLANSharing(enabled: true, customAPIKey: nil, requireAPIKey: true, restartAgent: true)
        #expect(enabled.enabled && enabled.bindHost == "0.0.0.0" && enabled.generatedNewKey && enabled.apiKey.count == 32)
        #expect(svc.status().apiKey == enabled.apiKey && cmds.current.contains { $0.first == "bootout" } && cmds.current.contains { $0.first == "bootstrap" })

        let disabled = try await svc.setLANSharing(enabled: false, restartAgent: false)
        #expect(!disabled.enabled && disabled.bindHost == "127.0.0.1" && disabled.apiKey == enabled.apiKey)
        let env = try #require(try TestHelpers.readPlist(at: plistURL)["EnvironmentVariables"] as? [String: String])
        #expect(env["EXISTING_FLAG"] == "keep" && env["GEMINI_GATEWAY_API_KEY"] == enabled.apiKey)
        #expect((try FileManager.default.attributesOfItem(atPath: plistURL.path)[.posixPermissions] as? NSNumber)?.intValue == 0o600)
    }

    @Test @MainActor
    func tierModelFilteringSanitizedDiagnosticsAndOptionalTTFT() throws {
        let store = AppStore(userDefaults: InMemoryUserDefaults())
        store.selectedConnectModel = "gemini-4-carbon"

        store.health = try JSONDecoder().decode(GatewayHealth.self, from: Data(TestHelpers.healthJSON(version: "0.1.37", tier: "free").utf8))
        #expect(store.connectEndpointSummary.models == ["gemini-4-auto"] && store.effectiveConnectModel == "gemini-4-auto")
        store.health = try JSONDecoder().decode(GatewayHealth.self, from: Data(TestHelpers.healthJSON(version: "0.1.37", tier: "pro").utf8))
        #expect(store.connectEndpointSummary.models == ["gemini-4-auto", "gemini-4-helium", "gemini-4-neon"])
        store.health = try JSONDecoder().decode(GatewayHealth.self, from: Data(TestHelpers.healthJSON(version: "0.1.37", tier: "ultra").utf8))
        #expect(store.connectEndpointSummary.models == ClientConnectService.defaultModels && store.effectiveConnectModel == "gemini-4-carbon")

        // Sanitized diagnostics redacts custom host & never leaks API key
        store.apiKey = "super-secret-api-key-999"
        store.gatewayBaseURL = "http://my-private-mac.local:18090"
        store.health = try JSONDecoder().decode(GatewayHealth.self, from: Data(TestHelpers.healthJSON(version: "0.1.37", tier: "pro").utf8))
        let report = store.sanitizedDiagnosticsReport()
        #expect(report.contains("<custom-host>:18090") && report.contains("version=0.1.37") && report.contains("tier=pro"))
        #expect(!report.contains("super-secret-api-key-999") && !report.contains("my-private-mac.local"))
        store.gatewayBaseURL = "http://127.0.0.1:18090"
        #expect(store.sanitizedDiagnosticsReport().contains("`127.0.0.1:18090`"))

        // Optional TTFT decoding
        let withTTFT = try JSONDecoder().decode(UsageCounters.self, from: Data(#"{"requests_total":10,"requests_ok":10,"requests_failed":0,"sticky_hits":4,"sticky_misses":6,"tool_calls_total":3,"input_tokens_est":1000,"output_tokens_est":200,"cached_tokens_est":400,"total_elapsed_ms":12000,"avg_latency_ms":1200,"avg_ttft_ms":850}"#.utf8))
        let noTTFT = try JSONDecoder().decode(UsageCounters.self, from: Data(#"{"requests_total":1,"requests_ok":1,"requests_failed":0,"sticky_hits":0,"sticky_misses":1,"tool_calls_total":0,"input_tokens_est":10,"output_tokens_est":5,"cached_tokens_est":0,"total_elapsed_ms":500,"avg_latency_ms":500}"#.utf8))
        let reqTTFT = try JSONDecoder().decode(GatewayRequestRecord.self, from: Data(#"{"id":"req_1","timestamp":1700000000,"endpoint":"/v1/responses","model":"helium","thinking_level":"low","transport":"process_session","temporary":true,"sticky_hit":true,"tools_count":2,"tool_calls_count":1,"input_tokens_est":500,"output_tokens_est":120,"cached_tokens_est":300,"wait_ms":0,"elapsed_ms":2100,"ttft_ms":740,"status":"ok"}"#.utf8))
        #expect(withTTFT.avgTtftMs == 850 && noTTFT.avgTtftMs == nil && reqTTFT.ttftMs == 740)
    }
}
