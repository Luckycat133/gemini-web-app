import Darwin
import Foundation

public struct LANSharingStatus: Sendable, Equatable {
    public let enabled: Bool
    public let bindHost: String
    public let lanIPv4: String?
    public let apiKey: String
    public let generatedNewKey: Bool

    public init(enabled: Bool, bindHost: String, lanIPv4: String?, apiKey: String, generatedNewKey: Bool = false) {
        self.enabled = enabled
        self.bindHost = bindHost
        self.lanIPv4 = lanIPv4
        self.apiKey = apiKey
        self.generatedNewKey = generatedNewKey
    }

    public var shareBaseURL: String? {
        guard enabled, let lanIPv4, !lanIPv4.isEmpty else { return nil }
        return "http://\(lanIPv4):18090/v1"
    }
}

public struct LANSharingService: Sendable {
    public static let gatewayLabel = "com.gemini-web-mcp.gateway"

    public let plistURL: URL
    public let uid: uid_t
    private let runner: (@Sendable (String, [String]) async -> (Int32, String))?

    public init(
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser,
        plistURL: URL? = nil, uid: uid_t = getuid(),
        runner: (@Sendable (String, [String]) async -> (Int32, String))? = nil
    ) {
        self.plistURL = plistURL ?? homeDirectory.appendingPathComponent("Library/LaunchAgents/\(Self.gatewayLabel).plist")
        self.uid = uid
        self.runner = runner
    }

    public func status() -> LANSharingStatus {
        let lanIP = Self.detectPrimaryLANIPv4()
        guard let data = try? Data(contentsOf: plistURL),
              let raw = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]
        else { return LANSharingStatus(enabled: false, bindHost: "127.0.0.1", lanIPv4: lanIP, apiKey: "") }
        let args = raw["ProgramArguments"] as? [String] ?? []
        let env = raw["EnvironmentVariables"] as? [String: String] ?? [:]
        let apiKey = (env["GEMINI_GATEWAY_API_KEY"] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let host = Self.extractHost(from: args) ?? "127.0.0.1"
        return LANSharingStatus(enabled: host == "0.0.0.0", bindHost: host, lanIPv4: lanIP, apiKey: apiKey)
    }

    public static func generateRandomKey() -> String {
        var buf = [UInt8](repeating: 0, count: 16)
        _ = SecRandomCopyBytes(kSecRandomDefault, 16, &buf)
        return buf.map { String(format: "%02x", $0) }.joined()
    }

    public func setLANSharing(enabled: Bool, customAPIKey: String? = nil, requireAPIKey: Bool? = nil, restartAgent: Bool = true) async throws -> LANSharingStatus {
        let lanIP = Self.detectPrimaryLANIPv4()
        let targetHost = enabled ? "0.0.0.0" : "127.0.0.1"
        guard FileManager.default.fileExists(atPath: plistURL.path) else {
            return LANSharingStatus(enabled: enabled, bindHost: targetHost, lanIPv4: lanIP, apiKey: "")
        }
        var dict = (try PropertyListSerialization.propertyList(from: try Data(contentsOf: plistURL), format: nil) as? [String: Any]) ?? [:]
        dict["ProgramArguments"] = Self.updatingHostArgument(in: dict["ProgramArguments"] as? [String] ?? [], to: targetHost)
        var env = dict["EnvironmentVariables"] as? [String: String] ?? [:]

        var generatedNewKey = false
        let existingKey = (env["GEMINI_GATEWAY_API_KEY"] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedKey: String
        if let requireAPIKey {
            if requireAPIKey {
                let trimmed = (customAPIKey ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty { resolvedKey = trimmed }
                else if !existingKey.isEmpty { resolvedKey = existingKey }
                else { resolvedKey = Self.generateRandomKey(); generatedNewKey = true }
                env["GEMINI_GATEWAY_API_KEY"] = resolvedKey
            } else {
                resolvedKey = ""
                env.removeValue(forKey: "GEMINI_GATEWAY_API_KEY")
            }
        } else {
            resolvedKey = existingKey
        }
        dict["EnvironmentVariables"] = env
        try SecureFileIO.writeAtomicPrivateFile(try PropertyListSerialization.data(fromPropertyList: dict, format: .xml, options: 0), to: plistURL)
        if restartAgent { try await reloadGatewayLaunchAgent() }
        return LANSharingStatus(enabled: enabled, bindHost: targetHost, lanIPv4: lanIP, apiKey: resolvedKey, generatedNewKey: generatedNewKey)
    }

    public static func detectPrimaryLANIPv4() -> String? {
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0, let firstAddr = ifaddr else { return nil }
        defer { freeifaddrs(ifaddr) }
        var candidates: [(name: String, ip: String)] = []
        var ptr: UnsafeMutablePointer<ifaddrs>? = firstAddr
        while let current = ptr {
            let iface = current.pointee
            let flags = Int32(iface.ifa_flags)
            if (flags & IFF_UP) != 0, (flags & IFF_LOOPBACK) == 0, let addr = iface.ifa_addr, addr.pointee.sa_family == sa_family_t(AF_INET) {
                var sin = addr.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { $0.pointee }
                var buf = [CChar](repeating: 0, count: Int(INET_ADDRSTRLEN))
                if inet_ntop(AF_INET, &sin.sin_addr, &buf, socklen_t(INET_ADDRSTRLEN)) != nil {
                    let ip = String(decoding: buf.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
                    if !ip.hasPrefix("127."), !ip.hasPrefix("169.254.") { candidates.append((String(cString: iface.ifa_name), ip)) }
                }
            }
            ptr = iface.ifa_next
        }
        return candidates.first { $0.name == "en0" }?.ip ?? candidates.first { $0.name == "en1" }?.ip ?? candidates.first?.ip
    }

    private static func extractHost(from args: [String]) -> String? {
        for (i, arg) in args.enumerated() {
            if arg == "--host", i + 1 < args.count { return args[i + 1] }
            if arg.hasPrefix("--host=") { return String(arg.dropFirst("--host=".count)) }
        }
        return nil
    }

    private static func updatingHostArgument(in args: [String], to host: String) -> [String] {
        var result = args
        for i in result.indices {
            if result[i] == "--host", i + 1 < result.count { result[i + 1] = host; return result }
            if result[i].hasPrefix("--host=") { result[i] = "--host=\(host)"; return result }
        }
        return result + ["--host", host]
    }

    private func reloadGatewayLaunchAgent() async throws {
        let run: @Sendable (String, [String]) async -> (Int32, String) = runner ?? { exe, args in
            let res = await BoundedProcessRunner.run(executable: exe, arguments: args, timeoutSeconds: 10)
            let err = res.stderr.trimmingCharacters(in: .whitespacesAndNewlines)
            return (res.exitCode, err.isEmpty ? "exit \(res.exitCode)" : err)
        }
        _ = await run("/bin/launchctl", ["bootout", "gui/\(uid)/\(Self.gatewayLabel)"])
        let delays = [250, 400, 600, 800, 1000]
        var lastErr = ""
        for attempt in 0..<5 {
            let (code, out) = await run("/bin/launchctl", ["bootstrap", "gui/\(uid)", plistURL.path])
            if code == 0 { return }
            lastErr = out
            try? await Task.sleep(for: .milliseconds(delays[attempt]))
        }
        throw ModuleManagerError.commandFailed("Failed to reload gateway LaunchAgent: \(lastErr)")
    }
}
