import Foundation

public enum ConnectClientID: String, CaseIterable, Identifiable, Sendable, Codable {
    case codex, claudeCode, openCode, zed, hermes, cursor, cline, genericOpenAI
    public var id: String { rawValue }

    public var supportsOneClick: Bool {
        switch self {
        case .codex, .claudeCode, .openCode, .zed: true
        case .hermes, .cursor, .cline, .genericOpenAI: false
        }
    }

    public var displayName: String {
        switch self {
        case .codex: "Codex CLI & Desktop"
        case .claudeCode: "Claude Code"
        case .openCode: "OpenCode"
        case .zed: "Zed"
        case .hermes: "Hermes Agent"
        case .cursor: "Cursor"
        case .cline: "Cline (VS Code)"
        case .genericOpenAI: "通用 OpenAI / Anthropic 客户端"
        }
    }
}

public struct RemoteSyncBundle: Sendable, Equatable {
    public let targetBaseURL, apiKey, model, shellEnvExport, codexConfigTOML, claudeCodeJSON, openCodeJSON: String

    public init(
        targetBaseURL: String, apiKey: String, model: String, shellEnvExport: String,
        codexConfigTOML: String, claudeCodeJSON: String, openCodeJSON: String
    ) {
        self.targetBaseURL = targetBaseURL; self.apiKey = apiKey; self.model = model
        self.shellEnvExport = shellEnvExport; self.codexConfigTOML = codexConfigTOML
        self.claudeCodeJSON = claudeCodeJSON; self.openCodeJSON = openCodeJSON
    }
}

public struct GatewayEndpointSummary: Sendable, Equatable {
    public let baseURL, openAIBaseURL, anthropicBaseURL, responsesURL, chatCompletionsURL, messagesURL, apiKeyPlaceholder: String
    public let models: [String]

    public init(
        baseURL: String, openAIBaseURL: String, anthropicBaseURL: String, responsesURL: String,
        chatCompletionsURL: String, messagesURL: String, apiKeyPlaceholder: String, models: [String]
    ) {
        self.baseURL = baseURL; self.openAIBaseURL = openAIBaseURL; self.anthropicBaseURL = anthropicBaseURL
        self.responsesURL = responsesURL; self.chatCompletionsURL = chatCompletionsURL; self.messagesURL = messagesURL
        self.apiKeyPlaceholder = apiKeyPlaceholder; self.models = models
    }
}

public struct ConnectClientStatus: Identifiable, Sendable, Equatable {
    public let id: ConnectClientID
    public let name, snippet, snippetTitle: String
    public let configPath, launchCommand: String?
    public let supportsOneClick, configFileExists, isConfigured, matchesCurrentGateway, isActiveDefault: Bool

    public init(
        id: ConnectClientID, name: String, configPath: String?, supportsOneClick: Bool,
        configFileExists: Bool, isConfigured: Bool, matchesCurrentGateway: Bool,
        launchCommand: String?, snippet: String, snippetTitle: String, isActiveDefault: Bool = false
    ) {
        self.id = id; self.name = name; self.configPath = configPath; self.supportsOneClick = supportsOneClick
        self.configFileExists = configFileExists; self.isConfigured = isConfigured
        self.matchesCurrentGateway = matchesCurrentGateway; self.launchCommand = launchCommand
        self.snippet = snippet; self.snippetTitle = snippetTitle; self.isActiveDefault = isActiveDefault
    }
}

public enum LogSource: String, CaseIterable, Sendable, Identifiable {
    case gateway, approver
    public var id: String { rawValue }
    public var displayName: String { self == .gateway ? "API Gateway" : "Auto-Approver" }
}

public enum LogLevel: String, CaseIterable, Sendable, Comparable {
    case debug, info, success, warning, error
    private var rank: Int {
        switch self {
        case .debug: 0
        case .info: 1
        case .success: 2
        case .warning: 3
        case .error: 4
        }
    }
    public static func < (lhs: LogLevel, rhs: LogLevel) -> Bool { lhs.rank < rhs.rank }
}

public struct ParsedLogEntry: Sendable, Equatable, Identifiable {
    public let id: Int
    public let source: LogSource
    public let timestamp: String?
    public let level: LogLevel
    public let category, message, rawLine: String

    public init(id: Int, source: LogSource, timestamp: String?, level: LogLevel, category: String, message: String, rawLine: String) {
        self.id = id; self.source = source; self.timestamp = timestamp; self.level = level
        self.category = category; self.message = message; self.rawLine = rawLine
    }
}

public enum PreflightStatus: String, Sendable, Equatable, Codable {
    case ok, degraded, authError = "auth_error", unreachable
    var severityRank: Int {
        switch self { case .ok: 0; case .degraded: 1; case .authError: 2; case .unreachable: 3 }
    }
}

public struct EndpointPreflightItem: Identifiable, Sendable, Equatable {
    public let id, path, detail: String
    public let status: PreflightStatus
    public let latencyMs: Int

    public init(id: String, path: String, status: PreflightStatus, latencyMs: Int, detail: String) {
        self.id = id; self.path = path; self.status = status; self.latencyMs = latencyMs; self.detail = detail
    }
}

public struct EndpointPreflightReport: Sendable, Equatable {
    public let overallStatus: PreflightStatus
    public let items: [EndpointPreflightItem]
    public let checkedAt: Date

    public init(overallStatus: PreflightStatus, items: [EndpointPreflightItem], checkedAt: Date = Date()) {
        self.overallStatus = overallStatus; self.items = items; self.checkedAt = checkedAt
    }
}
