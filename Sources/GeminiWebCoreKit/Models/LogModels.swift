import Foundation

public enum LogSource: String, CaseIterable, Sendable, Identifiable {
    case gateway
    case approver

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .gateway: return "API Gateway"
        case .approver: return "Auto-Approver"
        }
    }
}

public enum LogLevel: String, CaseIterable, Sendable, Comparable {
    case debug
    case info
    case success
    case warning
    case error

    private var rank: Int {
        switch self {
        case .debug: return 0
        case .info: return 1
        case .success: return 2
        case .warning: return 3
        case .error: return 4
        }
    }

    public static func < (lhs: LogLevel, rhs: LogLevel) -> Bool {
        lhs.rank < rhs.rank
    }
}

public struct ParsedLogEntry: Sendable, Equatable, Identifiable {
    public let id: Int
    public let source: LogSource
    public let timestamp: String?
    public let level: LogLevel
    public let category: String
    public let message: String
    public let rawLine: String

    public init(
        id: Int,
        source: LogSource,
        timestamp: String?,
        level: LogLevel,
        category: String,
        message: String,
        rawLine: String
    ) {
        self.id = id
        self.source = source
        self.timestamp = timestamp
        self.level = level
        self.category = category
        self.message = message
        self.rawLine = rawLine
    }
}
