import Foundation

public struct CookieRefreshService: Sendable {
    public let cliURL: URL
    public let statusFileURL: URL
    public let cookieCacheURL: URL
    private let freshnessSeconds: TimeInterval

    public init(
        cliURL: URL? = nil,
        statusFileURL: URL? = nil,
        cookieCacheURL: URL? = nil,
        freshnessSeconds: TimeInterval = 50 * 60
    ) {
        let home = FileManager.default.homeDirectoryForCurrentUser
        self.cliURL = cliURL ?? home.appendingPathComponent(".local/bin/gemini-web-cli")
        self.statusFileURL = statusFileURL
            ?? home.appendingPathComponent(".local/state/gemini-web-mcp/cookie-refresh/status.json")
        self.cookieCacheURL = cookieCacheURL
            ?? home.appendingPathComponent(".local/state/gemini-web-mcp/cookies/.cli_browser_session.json")
        self.freshnessSeconds = freshnessSeconds
    }

    public func readLastStatus() -> CookieRefreshStatus? {
        guard let data = try? Data(contentsOf: statusFileURL) else { return nil }
        return try? JSONDecoder().decode(CookieRefreshStatus.self, from: data)
    }

    public func cookieCacheInfo() -> (fresh: Bool, modifiedAt: Date?) {
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: cookieCacheURL.path),
              let modified = attrs[.modificationDate] as? Date
        else {
            return (false, nil)
        }
        let age = Date().timeIntervalSince(modified)
        return (age >= 0 && age <= freshnessSeconds, modified)
    }

    public func runOnce(mode: String = "once") async -> CookieRefreshStatus {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                continuation.resume(returning: self.runOnceSync(mode: mode))
            }
        }
    }

    public func runOnceSync(mode: String = "once") -> CookieRefreshStatus {
        let nowISO = ISO8601DateFormatter().string(from: Date())
        let pid = Int(ProcessInfo.processInfo.processIdentifier)

        guard FileManager.default.isExecutableFile(atPath: cliURL.path) else {
            let status = CookieRefreshStatus(
                checkedAt: nowISO,
                mode: mode,
                ok: false,
                pid: pid,
                verified: false,
                error: "gemini-web-cli not found at \(cliURL.path)"
            )
            writeReceipt(status)
            return status
        }

        let proc = Process()
        proc.executableURL = cliURL
        proc.arguments = ["refresh-cookies"]
        var env = ProcessInfo.processInfo.environment
        let homePath = FileManager.default.homeDirectoryForCurrentUser.path
        let defaultPath = "\(homePath)/.local/bin:/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin"
        env["PATH"] = env["PATH"].map { "\($0):\(defaultPath)" } ?? defaultPath
        proc.environment = env

        let errPipe = Pipe()
        proc.standardInput = FileHandle.nullDevice
        proc.standardOutput = FileHandle.nullDevice
        proc.standardError = errPipe

        let errData: Data
        do {
            try proc.run()
            let timeoutWork = DispatchWorkItem {
                if proc.isRunning { proc.terminate() }
            }
            DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 90, execute: timeoutWork)
            errData = (try? errPipe.fileHandleForReading.readToEnd()) ?? Data()
            proc.waitUntilExit()
            timeoutWork.cancel()
        } catch {
            let status = CookieRefreshStatus(
                checkedAt: nowISO,
                mode: mode,
                ok: false,
                pid: pid,
                verified: false,
                error: error.localizedDescription
            )
            writeReceipt(status)
            return status
        }

        let errText = String(decoding: errData, as: UTF8.self)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let ok = (proc.terminationStatus == 0)
        let cache = cookieCacheInfo()
        let sanitizedErr: String? = ok ? nil : (
            errText.isEmpty ? "exit \(proc.terminationStatus)" : Self.sanitizeErrorSnippet(errText)
        )
        let status = CookieRefreshStatus(
            checkedAt: ISO8601DateFormatter().string(from: Date()),
            mode: mode,
            ok: ok,
            pid: pid,
            verified: ok && cache.fresh,
            error: sanitizedErr
        )
        writeReceipt(status)
        return status
    }

    private static func sanitizeErrorSnippet(_ raw: String) -> String {
        let singleLine = raw
            .replacingOccurrences(of: "\r", with: " ")
            .replacingOccurrences(of: "\n", with: " ")
        let lower = singleLine.lowercased()
        if lower.contains("__secure-1psid") || lower.contains("cookie:") || lower.contains("authorization:") {
            return "Cookie refresh CLI failed (output redacted for privacy)"
        }
        return String(singleLine.prefix(200))
    }

    public static func runOnceHeadlessSync() -> Int32 {
        let status = CookieRefreshService().runOnceSync(mode: "once")
        return status.ok ? 0 : 1
    }

    private func writeReceipt(_ status: CookieRefreshStatus) {
        let dir = statusFileURL.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        if let data = try? encoder.encode(status) {
            try? data.write(to: statusFileURL, options: [.atomic])
            try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: statusFileURL.path)
        }
    }
}
