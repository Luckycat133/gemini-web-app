import Foundation

public enum ConnectClientID: String, CaseIterable, Identifiable, Sendable, Codable {
    case codex
    case claudeCode
    case openCode
    case zed
    case aiIDEs
    case genericOpenAI

    public var id: String { rawValue }

    public var supportsOneClick: Bool {
        switch self {
        case .codex, .claudeCode, .openCode, .zed:
            return true
        case .aiIDEs, .genericOpenAI:
            return false
        }
    }

    public var displayName: String {
        switch self {
        case .codex: return "Codex"
        case .claudeCode: return "Claude Code"
        case .openCode: return "OpenCode"
        case .zed: return "Zed"
        case .aiIDEs: return "Grok Build / Devin Desktop"
        case .genericOpenAI: return "OpenAI / Anthropic Apps"
        }
    }
}

public struct GatewayEndpointSummary: Sendable, Equatable {
    public let baseURL: String
    public let openAIBaseURL: String
    public let anthropicBaseURL: String
    public let responsesURL: String
    public let chatCompletionsURL: String
    public let messagesURL: String
    public let apiKeyPlaceholder: String
    public let models: [String]

    public init(
        baseURL: String,
        openAIBaseURL: String,
        anthropicBaseURL: String,
        responsesURL: String,
        chatCompletionsURL: String,
        messagesURL: String,
        apiKeyPlaceholder: String,
        models: [String]
    ) {
        self.baseURL = baseURL
        self.openAIBaseURL = openAIBaseURL
        self.anthropicBaseURL = anthropicBaseURL
        self.responsesURL = responsesURL
        self.chatCompletionsURL = chatCompletionsURL
        self.messagesURL = messagesURL
        self.apiKeyPlaceholder = apiKeyPlaceholder
        self.models = models
    }
}

public struct ConnectClientStatus: Identifiable, Sendable, Equatable {
    public let id: ConnectClientID
    public let name: String
    public let configPath: String?
    public let supportsOneClick: Bool
    public let configFileExists: Bool
    public let isConfigured: Bool
    public let matchesCurrentGateway: Bool
    public let launchCommand: String?
    public let snippet: String
    public let snippetTitle: String

    public init(
        id: ConnectClientID,
        name: String,
        configPath: String?,
        supportsOneClick: Bool,
        configFileExists: Bool,
        isConfigured: Bool,
        matchesCurrentGateway: Bool,
        launchCommand: String?,
        snippet: String,
        snippetTitle: String
    ) {
        self.id = id
        self.name = name
        self.configPath = configPath
        self.supportsOneClick = supportsOneClick
        self.configFileExists = configFileExists
        self.isConfigured = isConfigured
        self.matchesCurrentGateway = matchesCurrentGateway
        self.launchCommand = launchCommand
        self.snippet = snippet
        self.snippetTitle = snippetTitle
    }
}
