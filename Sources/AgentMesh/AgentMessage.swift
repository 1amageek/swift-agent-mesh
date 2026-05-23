import Foundation

public struct AgentMessage: Sendable, Codable, Hashable, Identifiable {

    public var id: MessageID
    public var roomID: RoomID
    public var senderID: AgentID
    public var kind: AgentMessageKind
    public var body: String
    public var mentions: [AgentID]
    public var threadID: MessageID?
    public var causality: [MessageID]
    public var createdAt: Date
    public var metadata: [String: String]

    public init(
        id: MessageID = MessageID(),
        roomID: RoomID,
        senderID: AgentID,
        kind: AgentMessageKind = .message,
        body: String,
        mentions: [AgentID] = [],
        threadID: MessageID? = nil,
        causality: [MessageID] = [],
        createdAt: Date = Date(),
        metadata: [String: String] = [:]
    ) {
        self.id = id
        self.roomID = roomID
        self.senderID = senderID
        self.kind = kind
        self.body = body
        self.mentions = mentions
        self.threadID = threadID
        self.causality = causality
        self.createdAt = createdAt
        self.metadata = metadata
    }
}

public enum AgentMessageKind: String, Sendable, Codable, Hashable {
    case message
    case question
    case answer
    case task
    case decision
    case status
    case error
}

public struct AgentRoom: Sendable, Codable, Hashable, Identifiable {

    public var id: RoomID
    public var title: String
    public var participants: [AgentParticipant]
    public var status: AgentRoomStatus
    public var createdAt: Date
    public var updatedAt: Date
    public var metadata: [String: String]

    public init(
        id: RoomID,
        title: String,
        participants: [AgentParticipant],
        status: AgentRoomStatus = .open,
        createdAt: Date = Date(),
        updatedAt: Date = Date(),
        metadata: [String: String] = [:]
    ) {
        self.id = id
        self.title = title
        self.participants = participants
        self.status = status
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.metadata = metadata
    }
}

public enum AgentRoomStatus: String, Sendable, Codable, Hashable {
    case open
    case waiting
    case resolved
    case archived
}
