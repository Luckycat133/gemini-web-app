import Foundation
import ServiceManagement

public protocol LaunchAtLoginControlling: Sendable {
    func isEnabled() -> Bool
    func setEnabled(_ enabled: Bool) throws
}

public struct LaunchAtLoginService: LaunchAtLoginControlling, Sendable {
    public let isAppBundleProvider: @Sendable () -> Bool
    private let statusProvider: @Sendable () -> SMAppService.Status
    private let registerAction: @Sendable () throws -> Void
    private let unregisterAction: @Sendable () throws -> Void

    public init(
        isAppBundleProvider: @escaping @Sendable () -> Bool = Self.defaultIsAppBundle,
        statusProvider: @escaping @Sendable () -> SMAppService.Status = { SMAppService.mainApp.status },
        registerAction: @escaping @Sendable () throws -> Void = { try SMAppService.mainApp.register() },
        unregisterAction: @escaping @Sendable () throws -> Void = { try SMAppService.mainApp.unregister() }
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
}
