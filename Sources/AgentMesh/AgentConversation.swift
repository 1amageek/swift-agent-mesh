import Foundation

public actor AgentConversation {

    public let roomID: RoomID
    private let store: AgentRoomStore

    public init(roomID: RoomID, store: AgentRoomStore) {
        self.roomID = roomID
        self.store = store
    }

    @discardableResult
    public func post(
        _ body: String,
        from senderID: AgentID,
        kind: AgentMessageKind = .message,
        mentions: [AgentID] = [],
        threadID: MessageID? = nil,
        causality: [MessageID] = [],
        metadata: [String: String] = [:]
    ) async throws -> MessageID {
        let message = AgentMessage(
            roomID: roomID,
            senderID: senderID,
            kind: kind,
            body: body,
            mentions: mentions,
            threadID: threadID,
            causality: causality,
            metadata: metadata
        )
        return try await store.append(message)
    }

    public func messages(after messageID: MessageID? = nil) async throws -> [AgentMessage] {
        try await store.messages(in: roomID, after: messageID)
    }

    public func waitForMessages(
        after messageID: MessageID? = nil,
        addressedTo agentID: AgentID? = nil,
        excludingSenderID excludedSenderID: AgentID? = nil,
        timeout: Duration = .seconds(30)
    ) async throws -> [AgentMessage] {
        try await store.waitForMessages(
            in: roomID,
            after: messageID,
            addressedTo: agentID,
            excludingSenderID: excludedSenderID,
            timeout: timeout
        )
    }
}
