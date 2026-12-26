import Darwin
import Foundation
import ServiceManagement

public protocol LaunchAtLoginControlling: Sendable {
    func isEnabled() -> Bool
    func setEnabled(_ enabled: Bool) throws
}

/// Manages Studio auto-launch at macOS login via a clean user LaunchAgent
/// (`~/Library/LaunchAgents/com.gemini-web-mcp.studio.plist` invoking `/usr/bin/open -g <app>`).
/// Using LaunchServices (`open -g`) guarantees single-instance launch, preserves local self-signed
/// TCC grants across re-signs, and avoids `SMAppService.mainApp` Team-ID approval issues.
public struct LaunchAtLoginService: LaunchAtLoginControlling, Sendable {
    public static let launchAgentLabel = "com.gemini-web-mcp.studio"

    public let isAppBundleProvider: @Sendable () -> Bool
    private let statusProvider: @Sendable () -> SMAppService.Status
    private let registerAction: @Sendable () throws -> Void
    private let unregisterAction: @Sendable () throws -> Void

    public init(
        launchAgentsDirectory: URL? = nil,
        appBundleURL: URL? = nil,
        uid: UInt32 = getuid(),
        isAppBundleProvider: @escaping @Sendable () -> Bool = Self.defaultIsAppBundle,
        runLaunchctl: (@Sendable ([String]) -> Int32)? = nil
    ) {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let agentsDir = launchAgentsDirectory ?? home.appendingPathComponent("Library/LaunchAgents")
        let plistURL = agentsDir.appendingPathComponent("\(Self.launchAgentLabel).plist")
        let resolvedAppURL = appBundleURL ?? Self.defaultAppBundleURL(homeDirectory: home)
        let launchctl = runLaunchctl ?? Self.defaultRunLaunchctl

        self.isAppBundleProvider = isAppBundleProvider
        self.statusProvider = {
            if FileManager.default.fileExists(atPath: plistURL.path) {
                return .enabled
            }
            return .notRegistered
        }
        self.registerAction = {
            try Self.writeLaunchAgentPlist(to: plistURL, appBundleURL: resolvedAppURL)
            // Ensure legacy SMAppService entry does not double-launch alongside LaunchAgent.
            if isAppBundleProvider(), SMAppService.mainApp.status == .enabled {
                try? SMAppService.mainApp.unregister()
            }
            _ = launchctl(["enable", "gui/\(uid)/\(Self.launchAgentLabel)"])
        }
        self.unregisterAction = {
            _ = launchctl(["bootout", "gui/\(uid)/\(Self.launchAgentLabel)"])
            if FileManager.default.fileExists(atPath: plistURL.path) {
                try FileManager.default.removeItem(at: plistURL)
            }
            if isAppBundleProvider(), SMAppService.mainApp.status == .enabled {
                try? SMAppService.mainApp.unregister()
            }
        }
    }

    public init(
        isAppBundleProvider: @escaping @Sendable () -> Bool,
        statusProvider: @escaping @Sendable () -> SMAppService.Status,
        registerAction: @escaping @Sendable () throws -> Void,
        unregisterAction: @escaping @Sendable () throws -> Void
    ) {
        self.isAppBundleProvider = isAppBundleProvider
        self.statusProvider = statusProvider
        self.registerAction = registerAction
        self.unregisterAction = unregisterAction
    }

    public func isEnabled() -> Bool {
        guard isAppBundleProvider() else { return false }
        return statusProvider() == .enabled
    }

    public func setEnabled(_ enabled: Bool) throws {
        guard isAppBundleProvider() else { return }
        if enabled {
            try registerAction()
        } else {
            try unregisterAction()
        }
    }

    public static func defaultIsAppBundle() -> Bool {
        let path = Bundle.main.bundlePath
        return path.hasSuffix(".app") || path.contains(".app/")
    }

    public static func defaultAppBundleURL(
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser
    ) -> URL {
        let current = Bundle.main.bundleURL
        if current.pathExtension == "app" {
            return current
        }
        let userApp = homeDirectory.appendingPathComponent("Applications/Gemini Web Studio.app")
        if FileManager.default.fileExists(atPath: userApp.path) {
            return userApp
        }
        return URL(fileURLWithPath: "/Applications/Gemini Web Studio.app")
    }

    public static func writeLaunchAgentPlist(to url: URL, appBundleURL: URL) throws {
        let dir = url.deletingLastPathComponent()
        if let symlinkURL = SecureFileIO.findSymlinkInAncestorsOrTarget(fileURL: url, directoryURL: dir) {
            throw SecureFileIOError.symlinkRefused(symlinkURL)
        }
        try FileManager.default.createDirectory(
            at: dir,
            withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700]
        )
        let dict: [String: Any] = [
            "Label": launchAgentLabel,
            "ProgramArguments": ["/usr/bin/open", "-g", appBundleURL.path],
            "LimitLoadToSessionType": "Aqua",
            "ProcessType": "Interactive",
            "RunAtLoad": true,
            "KeepAlive": false,
        ]
        let data = try PropertyListSerialization.data(fromPropertyList: dict, format: .xml, options: 0)
        try SecureFileIO.writeAtomicPrivateFile(data, to: url)
    }

    private static func defaultRunLaunchctl(_ arguments: [String]) -> Int32 {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/bin/launchctl")
        proc.arguments = arguments
        proc.standardInput = FileHandle.nullDevice
        proc.standardOutput = FileHandle.nullDevice
        proc.standardError = FileHandle.nullDevice
        do {
            try proc.run()
            proc.waitUntilExit()
            return proc.terminationStatus
        } catch {
            return -1
        }
    }
}
