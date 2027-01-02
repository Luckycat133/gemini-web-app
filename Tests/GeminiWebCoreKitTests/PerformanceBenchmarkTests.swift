import Foundation
import Testing
@testable import GeminiWebCoreKit

struct PerformanceBenchmarkTests {
    private static func measureMs(_ iterations: Int = 1, _ block: () throws -> Void) rethrows -> Double {
        let start = ContinuousClock.now
        for _ in 0..<iterations {
            try block()
        }
        let dur = start.duration(to: .now)
        return Double(dur.components.seconds) * 1000.0
            + Double(dur.components.attoseconds) / 1_000_000_000_000_000.0
    }

    private static func measureAsyncMs(_ block: () async throws -> Void) async rethrows -> Double {
        let start = ContinuousClock.now
        try await block()
        let dur = start.duration(to: .now)
        return Double(dur.components.seconds) * 1000.0
            + Double(dur.components.attoseconds) / 1_000_000_000_000_000.0
    }

    @Test
    func benchmarkHotPaths() async throws {
        // 1. StudioLocalizationCatalog.translate (10,000 lookups per category)
        let exactInputs = ["Overview", "Refresh Now", "Reserve Guard", "Test All Endpoints", "Attached Chats"]
        let exactMs = Self.measureMs {
            var acc = 0
            for i in 0..<10_000 {
                acc &+= StudioLocalizationCatalog.translate(exactInputs[i % exactInputs.count], to: .ja).count
            }
            #expect(acc > 0)
        }

        let interpInputs = [
            "in 120 / out 45 / cached 80",
            "amnesia 2 · refusal 1",
            "3 retries",
            "12s ago",
            "5 archived · 2 retained",
        ]
        let interpMs = Self.measureMs {
            var acc = 0
            for i in 0..<10_000 {
                acc &+= StudioLocalizationCatalog.translate(interpInputs[i % interpInputs.count], to: .ja).count
            }
            #expect(acc > 0)
        }

        let unmatchedInputs = ["gemini-4-neon", "req_7199a959a8c5", "HTTP 502 Bad Gateway", "/v1/messages", "ok"]
        let unmatchedMs = Self.measureMs {
            var acc = 0
            for i in 0..<10_000 {
                acc &+= StudioLocalizationCatalog.translate(unmatchedInputs[i % unmatchedInputs.count], to: .ja).count
            }
            #expect(acc > 0)
        }

        // 2. EndpointPreflightService.redact (5,000 clean + 5,000 secret-bearing)
        let cleanRedactMs = Self.measureMs {
            var acc = 0
            for _ in 0..<5_000 {
                acc &+= EndpointPreflightService.redact("HTTP 503 Upstream temporarily unavailable", apiKey: "gw-test-key").count
            }
            #expect(acc > 0)
        }
        let secretRedactMs = Self.measureMs {
            var acc = 0
            for _ in 0..<5_000 {
                acc &+= EndpointPreflightService.redact(
                    #"Authorization: Basic dXNlcjpwYXNz {"x-api-key": "sec123"} Cookie: a=1; __Secure-1PSID=rawcookie999"#,
                    apiKey: "gw-test-key"
                ).count
            }
            #expect(acc > 0)
        }

        // 3. MCPMonitorSnapshot ISO-8601 decoding (5,000x)
        let isoPayload = Data(#"{"available":true,"source_label":"gateway","observed_at":"2027-01-02T15:30:45.123456Z"}"#.utf8)
        let decoder = JSONDecoder()
        let isoMs = try Self.measureMs {
            var acc = 0.0
            for _ in 0..<5_000 {
                let snap = try decoder.decode(MCPMonitorSnapshot.self, from: isoPayload)
                acc += snap.observedAt.timeIntervalSince1970
            }
            #expect(acc > 0)
        }

        // 4. LogTailer on a 4 MB log file (cold tail, 100x warm cached tail, and 5,000 line parses)
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("bench-log-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let bigLog = tempDir.appendingPathComponent("gateway.log")
        let sampleLines = [
            "2027-01-02 23:10:01.123 | INFO     | gemini_webapi.client:init:346 - Session ready\n",
            "2027-01-02 23:10:02 WARNING gemini_web_gateway.stream_telemetry: gateway_request_error model=neon status=502\n",
            "[2027-01-02 23:10:03] [APPROVED] Always allow clicked on Gemini.app\n",
            "2027-01-02 23:10:04 INFO gateway_request id=req_1 model=neon elapsed_ms=420\n",
        ]
        let block = sampleLines.joined()
        let repeated = String(repeating: block, count: 14_000) // ~4.2 MB
        try repeated.write(to: bigLog, atomically: true, encoding: .utf8)

        let tailer = LogTailer(gatewayLogURL: bigLog, approverLogURL: tempDir.appendingPathComponent("ap.log"))
        let coldTailMs = Self.measureMs {
            let entries = tailer.tail(source: .gateway, maxLines: 250)
            #expect(entries.count == 250)
        }
        let warmTail100Ms = Self.measureMs {
            var total = 0
            for _ in 0..<100 {
                total += tailer.tail(source: .gateway, maxLines: 250).count
            }
            #expect(total == 25_000)
        }
        let parse5kMs = Self.measureMs {
            var acc = 0
            for i in 0..<5_000 {
                let entry = tailer.parse(line: sampleLines[i % sampleLines.count], index: i, source: .gateway)
                acc += entry.message.count
            }
            #expect(acc > 0)
        }

        // 5. ModuleManager.statusAll() with simulated 30ms subprocess latency (cold vs warm)
        let binDir = tempDir.appendingPathComponent("bin", isDirectory: true)
        try FileManager.default.createDirectory(at: binDir, withIntermediateDirectories: true)
        for name in ["gemini-web-gateway", "gemini-web-mcp", "gemini-auto-approve", "agy"] {
            let u = binDir.appendingPathComponent(name)
            try "#!/bin/sh\nexit 0\n".write(to: u, atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: u.path)
        }
        let mgr = ModuleManager(
            homeDirectory: tempDir,
            launchAgentsDirectory: tempDir.appendingPathComponent("LaunchAgents"),
            binDirectory: binDir,
            environment: ["RAE_AGY_BIN": binDir.appendingPathComponent("agy").path],
            runCommand: { exe, args in
                try? await Task.sleep(for: .milliseconds(30))
                if args == ["--version"] {
                    return CommandOutput(exitCode: 0, stdout: "\(URL(fileURLWithPath: exe).lastPathComponent) 0.1.43\n", stderr: "")
                }
                return CommandOutput(exitCode: 0, stdout: "state = running\npid = 4242\n", stderr: "")
            },
            syncCommandRunner: { _, _ in
                Thread.sleep(forTimeInterval: 0.030)
                return CommandOutput(exitCode: 0, stdout: "NAME TYPE STATUS COMMAND/URL\ngemini-web-mcp stdio ready /bin/x\n", stderr: "")
            }
        )
        let statusColdMs = await Self.measureAsyncMs {
            let mods = await mgr.statusAll()
            #expect(mods.count == 3)
        }
        let statusWarmMs = await Self.measureAsyncMs {
            let mods = await mgr.statusAll()
            #expect(mods.count == 3)
        }

        // 6. CookieRefreshService.sanitizeErrorSnippet (5,000 clean strings)
        let cookieSanitizeMs = Self.measureMs {
            var acc = 0
            for _ in 0..<5_000 {
                acc &+= CookieRefreshService.sanitizeErrorSnippet("Chrome profile locked; retry in 5 seconds").count
            }
            #expect(acc > 0)
        }

        print(String(format: "BENCH_EXACT_10K=%.2fms", exactMs))
        print(String(format: "BENCH_INTERP_10K=%.2fms", interpMs))
        print(String(format: "BENCH_UNMATCHED_10K=%.2fms", unmatchedMs))
        print(String(format: "BENCH_REDACT_CLEAN_5K=%.2fms", cleanRedactMs))
        print(String(format: "BENCH_REDACT_SECRET_5K=%.2fms", secretRedactMs))
        print(String(format: "BENCH_ISO8601_5K=%.2fms", isoMs))
        print(String(format: "BENCH_LOG_COLD_4MB=%.2fms", coldTailMs))
        print(String(format: "BENCH_LOG_WARM_100X=%.2fms", warmTail100Ms))
        print(String(format: "BENCH_LOG_PARSE_5K=%.2fms", parse5kMs))
        print(String(format: "BENCH_STATUS_ALL_COLD=%.2fms", statusColdMs))
        print(String(format: "BENCH_STATUS_ALL_WARM=%.2fms", statusWarmMs))
        print(String(format: "BENCH_COOKIE_SANITIZE_5K=%.2fms", cookieSanitizeMs))
    }

    @Test
    func fastPathCorrectnessInvariants() async throws {
        // 1. ISO-8601 fast parser matches ISO8601DateFormatter across UTC, fractional, offsets, leap day, and rejects invalid dates
        let fracFmt = ISO8601DateFormatter()
        fracFmt.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let stdFmt = ISO8601DateFormatter()
        stdFmt.formatOptions = [.withInternetDateTime]

        let validSamples = [
            "2027-01-02T15:30:45Z",
            "2027-01-02T15:30:45.123456Z",
            "2024-02-29T23:59:59+08:00",
            "2026-07-04T00:00:00.5-05:30",
        ]
        for sample in validSamples {
            let fast = MCPMonitorSnapshot.parseFastISO8601UTC(sample)
            let ref = fracFmt.date(from: sample) ?? stdFmt.date(from: sample)
            #expect(fast != nil)
            #expect(ref != nil)
            if let fast, let ref {
                #expect(abs(fast.timeIntervalSince1970 - ref.timeIntervalSince1970) < 0.001)
            }
        }
        #expect(MCPMonitorSnapshot.parseFastISO8601UTC("2027-02-30T12:00:00Z") == nil)
        #expect(MCPMonitorSnapshot.parseFastISO8601UTC("2027-01-02T15:30:45.123") == nil)
        #expect(MCPMonitorSnapshot.parseISO8601Date("not-a-date") == nil)

        // 2. ModuleManager BinaryVersionCache avoids duplicate --version calls and invalidates on file change
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("perf-inv-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let binDir = tempDir.appendingPathComponent("bin", isDirectory: true)
        try FileManager.default.createDirectory(at: binDir, withIntermediateDirectories: true)
        let gwBin = binDir.appendingPathComponent("gemini-web-gateway")
        try "#!/bin/sh\nexit 0\n".write(to: gwBin, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: gwBin.path)

        final class Counter: @unchecked Sendable {
            private let lock = NSLock()
            var versionCalls = 0
            func inc() -> Int {
                lock.lock()
                defer { lock.unlock() }
                versionCalls += 1
                return versionCalls
            }
        }
        let counter = Counter()
        let mgr = ModuleManager(
            homeDirectory: tempDir,
            launchAgentsDirectory: tempDir.appendingPathComponent("LaunchAgents"),
            binDirectory: binDir,
            runCommand: { _, args in
                if args == ["--version"] {
                    let n = counter.inc()
                    return CommandOutput(exitCode: 0, stdout: "gemini-web-gateway 0.1.\(n)\n", stderr: "")
                }
                return CommandOutput(exitCode: 1, stdout: "", stderr: "Could not find service")
            }
        )
        let s1 = await mgr.status(for: .api)
        let s2 = await mgr.status(for: .api)
        #expect(s1.version == "0.1.1")
        #expect(s2.version == "0.1.1")
        #expect(counter.versionCalls == 1)

        // Mutate binary size/mtime -> cache must automatically invalidate
        try "#!/bin/sh\n# upgraded binary\nexit 0\n".write(to: gwBin, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: gwBin.path)
        let s3 = await mgr.status(for: .api)
        #expect(s3.version == "0.1.2")
        #expect(counter.versionCalls == 2)

        // 3. Redaction & cookie sanitization parity on tricky secrets
        #expect(EndpointPreflightService.redact("Bearer tok_abc123", apiKey: nil) == "Bearer [REDACTED]")
        #expect(EndpointPreflightService.redact("HTTP 503 Upstream temporarily unavailable", apiKey: "gw-secret") == "HTTP 503 Upstream temporarily unavailable")
        #expect(CookieRefreshService.sanitizeErrorSnippet("Bearer secret_token").contains("redacted"))
        #expect(CookieRefreshService.sanitizeErrorSnippet("foo%3D__Secure-1PSID%3Dxyz").contains("redacted"))
        #expect(CookieRefreshService.sanitizeErrorSnippet("Chrome profile locked") == "Chrome profile locked")
    }
}
