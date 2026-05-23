import Foundation

public struct AgentID: Sendable, Codable, Hashable, ExpressibleByStringLiteral {

    public var rawValue: String

    public init(_ rawValue: String) {
        self.rawValue = rawValue
    }

    public init(stringLiteral value: StringLiteralType) {
        self.rawValue = value
    }
}

public struct RoomID: Sendable, Codable, Hashable, ExpressibleByStringLiteral {

    public var rawValue: String

    public init(_ rawValue: String) {
        self.rawValue = rawValue
    }

    public init(stringLiteral value: StringLiteralType) {
        self.rawValue = value
    }
}

public struct MessageID: Sendable, Codable, Hashable {

    public var rawValue: UUID

    public init(_ rawValue: UUID = UUID()) {
        self.rawValue = rawValue
    }
}

public struct AgentParticipant: Sendable, Codable, Hashable {

    public var id: AgentID
    public var displayName: String
    public var provider: AgentProvider
    public var metadata: [String: String]

    public init(
        id: AgentID,
        displayName: String,
        provider: AgentProvider,
        metadata: [String: String] = [:]
    ) {
        self.id = id
        self.displayName = displayName
        self.provider = provider
        self.metadata = metadata
    }
}

public enum AgentProvider: Sendable, Codable, Hashable {
    case codex
    case claudeCode
    case custom(String)
}
