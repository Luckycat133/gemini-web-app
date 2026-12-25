import Darwin
import Foundation

public struct LANSharingStatus: Sendable, Equatable {
    public let enabled: Bool
    public let bindHost: String
    public let lanIPv4: String?
    public let apiKey: String
    public let generatedNewKey: Bool

    public init(
        enabled: Bool,
        bindHost: String,
        lanIPv4: String?,
        apiKey: String,
        generatedNewKey: Bool = false
    ) {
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
        plistURL: URL? = nil,
        uid: uid_t = getuid(),
        runner: (@Sendable (String, [String]) async -> (Int32, String))? = nil
    ) {
        self.plistURL = plistURL ?? homeDirectory
            .appendingPathComponent("Library/LaunchAgents/\(Self.gatewayLabel).plist")
        self.uid = uid
        self.runner = runner
    }

    public func status() -> LANSharingStatus {
        let lanIP = Self.detectPrimaryLANIPv4()
        guard let data = try? Data(contentsOf: plistURL),
              let raw = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]
        else {
            return LANSharingStatus(enabled: false, bindHost: "127.0.0.1", lanIPv4: lanIP, apiKey: "")
        }
        let args = raw["ProgramArguments"] as? [String] ?? []
        let env = raw["EnvironmentVariables"] as? [String: String] ?? [:]
        let apiKey = (env["GEMINI_GATEWAY_API_KEY"] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let host = Self.extractHost(from: args) ?? "127.0.0.1"
        let enabled = host == "0.0.0.0"
        return LANSharingStatus(enabled: enabled, bindHost: host, lanIPv4: lanIP, apiKey: apiKey)
    }

    public func setLANSharing(enabled: Bool, restartAgent: Bool = true) async throws -> LANSharingStatus {
        let lanIP = Self.detectPrimaryLANIPv4()
        guard FileManager.default.fileExists(atPath: plistURL.path) else {
            return LANSharingStatus(
                enabled: enabled,
                bindHost: enabled ? "0.0.0.0" : "127.0.0.1",
                lanIPv4: lanIP,
                apiKey: ""
            )
        }

        let data = try Data(contentsOf: plistURL)
        var dict = (try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]) ?? [:]
        var args = dict["ProgramArguments"] as? [String] ?? []
        var env = dict["EnvironmentVariables"] as? [String: String] ?? [:]

        let targetHost = enabled ? "0.0.0.0" : "127.0.0.1"
        args = Self.updatingHostArgument(in: args, to: targetHost)
        dict["ProgramArguments"] = args

        var generatedNewKey = false
        var currentKey = (env["GEMINI_GATEWAY_API_KEY"] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if enabled && currentKey.isEmpty {
            currentKey = Self.generateHexKey(bytes: 16)
            env["GEMINI_GATEWAY_API_KEY"] = currentKey
            generatedNewKey = true
        }
        if !env.isEmpty || generatedNewKey {
            dict["EnvironmentVariables"] = env
        }

        let updatedData = try PropertyListSerialization.data(fromPropertyList: dict, format: .xml, options: 0)
        try updatedData.write(to: plistURL, options: [.atomic])

        if restartAgent {
            await reloadGatewayLaunchAgent()
        }

        return LANSharingStatus(
            enabled: enabled,
            bindHost: targetHost,
            lanIPv4: lanIP,
            apiKey: currentKey,
            generatedNewKey: generatedNewKey
        )
    }

    public static func detectPrimaryLANIPv4() -> String? {
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0, let firstAddr = ifaddr else { return nil }
        defer { freeifaddrs(ifaddr) }

        var candidates: [(name: String, ip: String)] = []
        var ptr: UnsafeMutablePointer<ifaddrs>? = firstAddr
        while let current = ptr {
            let interface = current.pointee
            let flags = Int32(interface.ifa_flags)
            let isUp = (flags & IFF_UP) != 0
            let isLoopback = (flags & IFF_LOOPBACK) != 0
            if isUp && !isLoopback, let addr = interface.ifa_addr, addr.pointee.sa_family == sa_family_t(AF_INET) {
                let name = String(cString: interface.ifa_name)
                var sockaddrIn = addr.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { $0.pointee }
                var buffer = [CChar](repeating: 0, count: Int(INET_ADDRSTRLEN))
                if inet_ntop(AF_INET, &sockaddrIn.sin_addr, &buffer, socklen_t(INET_ADDRSTRLEN)) != nil {
                    let bytes = buffer.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }
                    let ip = String(decoding: bytes, as: UTF8.self)
                    if !ip.hasPrefix("127."), !ip.hasPrefix("169.254.") {
                        candidates.append((name, ip))
                    }
                }
            }
            ptr = interface.ifa_next
        }

        for preferred in ["en0", "en1"] {
            if let match = candidates.first(where: { $0.name == preferred }) {
                return match.ip
            }
        }
        return candidates.first?.ip
    }

    private static func extractHost(from args: [String]) -> String? {
        for (idx, arg) in args.enumerated() {
            if arg == "--host", idx + 1 < args.count {
                return args[idx + 1]
            }
            if arg.hasPrefix("--host=") {
                return String(arg.dropFirst("--host=".count))
            }
        }
        return nil
    }

    private static func updatingHostArgument(in args: [String], to host: String) -> [String] {
        var result = args
        var idx = 0
        while idx < result.count {
            if result[idx] == "--host" {
                if idx + 1 < result.count {
                    result[idx + 1] = host
                    return result
                }
            } else if result[idx].hasPrefix("--host=") {
                result[idx] = "--host=\(host)"
                return result
            }
            idx += 1
        }
        result.append(contentsOf: ["--host", host])
        return result
    }

    private static func generateHexKey(bytes: Int) -> String {
        var buffer = [UInt8](repeating: 0, count: bytes)
        _ = SecRandomCopyBytes(kSecRandomDefault, bytes, &buffer)
        return buffer.map { String(format: "%02x", $0) }.joined()
    }

    private func reloadGatewayLaunchAgent() async {
        let domainTarget = "gui/\(uid)/\(Self.gatewayLabel)"
        if let runner {
            _ = await runner("/bin/launchctl", ["bootout", domainTarget])
            _ = await runner("/bin/launchctl", ["bootstrap", "gui/\(uid)", plistURL.path])
            return
        }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/launchctl")
        process.arguments = ["bootout", domainTarget]
        process.standardOutput = Pipe()
        process.standardError = Pipe()
        try? process.run()
        process.waitUntilExit()

        let boot = Process()
        boot.executableURL = URL(fileURLWithPath: "/bin/launchctl")
        boot.arguments = ["bootstrap", "gui/\(uid)", plistURL.path]
        boot.standardOutput = Pipe()
        boot.standardError = Pipe()
        try? boot.run()
        boot.waitUntilExit()
    }
}
