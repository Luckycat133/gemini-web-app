import Foundation

public enum ModuleKind: String, CaseIterable, Codable, Sendable, Identifiable {
    case api, mcp, approve
    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .api: "API Gateway"
        case .mcp: "MCP Server"
        case .approve: "Mac Auto-Approver"
        }
    }

    public var subtitle: String {
        switch self {
        case .api: "Local Anthropic & OpenAI HTTP API (127.0.0.1:18090)"
        case .mcp: "Model Context Protocol server & CLI tools"
        case .approve: "Background confirmation card watcher for Gemini.app"
        }
    }

    public var symbolName: String {
        switch self {
        case .api: "network"
        case .mcp: "puzzlepiece.extension"
        case .approve: "checkmark.shield"
        }
    }

    public var launchAgentLabel: String? {
        switch self {
        case .api: "com.gemini-web-mcp.gateway"
        case .mcp: nil
        case .approve: "com.gemini-auto-approver.watch"
        }
    }
}

public enum ModuleAction: String, CaseIterable, Sendable { case install, uninstall, start, stop, restart }

public enum ModuleInstallState: String, Sendable, Equatable { case notInstalled, stopped, running, configured }

public struct ModuleStatus: Sendable, Equatable, Identifiable {
    public let kind: ModuleKind
    public let binaryPath, version, detail: String?
    public let binaryInstalled, serviceInstalled: Bool
    public let state: ModuleInstallState
    public let pid: Int?
    public var id: ModuleKind { kind }

    public init(
        kind: ModuleKind, binaryPath: String?, binaryInstalled: Bool, serviceInstalled: Bool,
        state: ModuleInstallState, pid: Int? = nil, version: String? = nil, detail: String? = nil
    ) {
        self.kind = kind; self.binaryPath = binaryPath; self.binaryInstalled = binaryInstalled
        self.serviceInstalled = serviceInstalled; self.state = state; self.pid = pid
        self.version = version; self.detail = detail
    }
}

public struct ApproverConfig: Sendable, Equatable {
    public var backend: String
    public var interval: Double
    public var preferPersistentAllow, approveAllButtons, allowDeleteGroup, requireLocalContext, restoreTab, skipQuestions: Bool
    public var extraAlwaysAllow, extraConversationAllow, extraAllow, extraAllowOnce, extraDeny, ignoreLabels: [String]

    public init(
        backend: String = "auto", interval: Double = 3.0, preferPersistentAllow: Bool = true,
        approveAllButtons: Bool = true, allowDeleteGroup: Bool = false, requireLocalContext: Bool = false,
        restoreTab: Bool = true, skipQuestions: Bool = true,
        extraAlwaysAllow: [String] = [], extraConversationAllow: [String] = [], extraAllow: [String] = [],
        extraAllowOnce: [String] = [], extraDeny: [String] = [], ignoreLabels: [String] = []
    ) {
        self.backend = backend; self.interval = interval; self.preferPersistentAllow = preferPersistentAllow
        self.approveAllButtons = approveAllButtons; self.allowDeleteGroup = allowDeleteGroup
        self.requireLocalContext = requireLocalContext; self.restoreTab = restoreTab; self.skipQuestions = skipQuestions
        self.extraAlwaysAllow = extraAlwaysAllow; self.extraConversationAllow = extraConversationAllow
        self.extraAllow = extraAllow; self.extraAllowOnce = extraAllowOnce
        self.extraDeny = extraDeny; self.ignoreLabels = ignoreLabels
    }
}

public struct CookieRefreshStatus: Codable, Sendable, Equatable {
    public let checkedAt, mode, error: String?
    public let ok: Bool
    public let pid: Int?
    public let verified: Bool?

    enum CodingKeys: String, CodingKey { case mode, ok, pid, verified, error; case checkedAt = "checked_at" }

    public init(checkedAt: String?, mode: String?, ok: Bool, pid: Int? = nil, verified: Bool? = nil, error: String? = nil) {
        self.checkedAt = checkedAt; self.mode = mode; self.ok = ok
        self.pid = pid; self.verified = verified; self.error = error
    }
}

public struct PermissionsSnapshot: Sendable, Equatable {
    public let accessibilityTrusted, chromeCookiesReadable, cookieCacheFresh, geminiAppRunning: Bool
    public let cookieCacheModifiedAt: Date?
    public let lastCookieRefresh: CookieRefreshStatus?
    public let appBundlePath: String

    public init(
        accessibilityTrusted: Bool, chromeCookiesReadable: Bool, cookieCacheFresh: Bool,
        cookieCacheModifiedAt: Date?, lastCookieRefresh: CookieRefreshStatus?, geminiAppRunning: Bool, appBundlePath: String
    ) {
        self.accessibilityTrusted = accessibilityTrusted; self.chromeCookiesReadable = chromeCookiesReadable
        self.cookieCacheFresh = cookieCacheFresh; self.cookieCacheModifiedAt = cookieCacheModifiedAt
        self.lastCookieRefresh = lastCookieRefresh; self.geminiAppRunning = geminiAppRunning; self.appBundlePath = appBundlePath
    }
}

public struct MCPClientRegistration: Sendable, Equatable, Identifiable {
    public let id, name, configPath, format: String
    public let detected, registered: Bool

    public init(id: String, name: String, configPath: String, detected: Bool, registered: Bool, format: String = "json") {
        self.id = id; self.name = name; self.configPath = configPath
        self.detected = detected; self.registered = registered; self.format = format
    }
}
