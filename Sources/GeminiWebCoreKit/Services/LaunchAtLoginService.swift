import Darwin
import Foundation
import ServiceManagement

public protocol LaunchAtLoginControlling: Sendable {
    func isEnabled() -> Bool
    func setEnabled(_ enabled: Bool) throws
}

public struct LaunchAtLoginService: LaunchAtLoginControlling, Sendable {
    public static let launchAgentLabel = "com.gemini-web-mcp.studio"

    public let isAppBundleProvider: @Sendable () -> Bool
    private let statusProvider: @Sendable () -> SMAppService.Status
    private let registerAction: @Sendable () throws -> Void
    private let unregisterAction: @Sendable () throws -> Void

    public init(
        launchAgentsDirectory: URL? = nil, appBundleURL: URL? = nil, uid: UInt32 = getuid(),
        isAppBundleProvider: @escaping @Sendable () -> Bool = Self.defaultIsAppBundle,
        runLaunchctl: (@Sendable ([String]) -> Int32)? = nil
    ) {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let plistURL = (launchAgentsDirectory ?? home.appendingPathComponent("Library/LaunchAgents")).appendingPathComponent("\(Self.launchAgentLabel).plist")
        let resolvedAppURL = appBundleURL ?? Self.defaultAppBundleURL(homeDirectory: home)
        let launchctl = runLaunchctl ?? { BoundedProcessRunner.runSync(executable: "/bin/launchctl", arguments: $0, timeoutSeconds: 8).exitCode }
        let target = "gui/\(uid)/\(Self.launchAgentLabel)"

        self.isAppBundleProvider = isAppBundleProvider
        self.statusProvider = { FileManager.default.fileExists(atPath: plistURL.path) ? .enabled : .notRegistered }
        self.registerAction = {
            try Self.writeLaunchAgentPlist(to: plistURL, appBundleURL: resolvedAppURL)
            if isAppBundleProvider(), SMAppService.mainApp.status == .enabled { try? SMAppService.mainApp.unregister() }
            _ = launchctl(["enable", target])
        }
        self.unregisterAction = {
            _ = launchctl(["bootout", target])
            if FileManager.default.fileExists(atPath: plistURL.path) { try FileManager.default.removeItem(at: plistURL) }
            if isAppBundleProvider(), SMAppService.mainApp.status == .enabled { try? SMAppService.mainApp.unregister() }
        }
    }

    public init(
        isAppBundleProvider: @escaping @Sendable () -> Bool, statusProvider: @escaping @Sendable () -> SMAppService.Status,
        registerAction: @escaping @Sendable () throws -> Void, unregisterAction: @escaping @Sendable () throws -> Void
    ) {
        self.isAppBundleProvider = isAppBundleProvider
        self.statusProvider = statusProvider
        self.registerAction = registerAction
        self.unregisterAction = unregisterAction
    }

    public func isEnabled() -> Bool { isAppBundleProvider() && statusProvider() == .enabled }

    public func setEnabled(_ enabled: Bool) throws {
        guard isAppBundleProvider() else { return }
        if enabled { try registerAction() } else { try unregisterAction() }
    }

    public static func defaultIsAppBundle() -> Bool {
        Bundle.main.bundlePath.hasSuffix(".app") || Bundle.main.bundlePath.contains(".app/")
    }

    public static func defaultAppBundleURL(homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser) -> URL {
        if Bundle.main.bundleURL.pathExtension == "app" { return Bundle.main.bundleURL }
        let userApp = homeDirectory.appendingPathComponent("Applications/Gemini Web Studio.app")
        return FileManager.default.fileExists(atPath: userApp.path) ? userApp : URL(fileURLWithPath: "/Applications/Gemini Web Studio.app")
    }

    public static func writeLaunchAgentPlist(to url: URL, appBundleURL: URL) throws {
        let dir = url.deletingLastPathComponent()
        if let sym = SecureFileIO.findSymlinkInAncestorsOrTarget(fileURL: url, directoryURL: dir) { throw SecureFileIOError.symlinkRefused(sym) }
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let dict: [String: Any] = [
            "Label": launchAgentLabel, "ProgramArguments": ["/usr/bin/open", "-g", appBundleURL.path],
            "LimitLoadToSessionType": "Aqua", "ProcessType": "Interactive", "RunAtLoad": true, "KeepAlive": false,
        ]
        try SecureFileIO.writeAtomicPrivateFile(try PropertyListSerialization.data(fromPropertyList: dict, format: .xml, options: 0), to: url)
    }
}
