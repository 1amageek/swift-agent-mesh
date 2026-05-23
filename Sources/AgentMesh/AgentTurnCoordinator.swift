import Foundation

public actor AgentTurnCoordinator {

    private let store: AgentRoomStore
    private let promptBuilder: AgentRoomPromptBuilder

    public init(
        store: AgentRoomStore,
        promptBuilder: AgentRoomPromptBuilder = AgentRoomPromptBuilder()
    ) {
        self.store = store
        self.promptBuilder = promptBuilder
    }

    @discardableResult
    public func runTurn(
        for agentID: AgentID,
        using runtime: any AgentRuntime,
        in roomID: RoomID,
        after messageID: MessageID? = nil,
        timeout: Duration = .seconds(30),
        workingDirectory: URL? = nil,
        additionalResponseMentions: [AgentID] = [],
        interactionHandler: (@Sendable (AgentInteractionRequest) async throws -> AgentInteractionResponse)? = nil
    ) async throws -> MessageID {
        let effectiveMessageID: MessageID?
        if let messageID {
            effectiveMessageID = messageID
        } else {
            effectiveMessageID = try await store.readCursor(roomID: roomID, agentID: agentID)?.lastReadMessageID
        }
        let addressedMessages = try await store.waitForMessages(
            in: roomID,
            after: effectiveMessageID,
            addressedTo: agentID,
            excludingSenderID: agentID,
            timeout: timeout
        )
        let room = try await store.room(for: roomID)
        let history = try await store.messages(in: roomID)
        let prompt = promptBuilder.prompt(room: room, recipientID: agentID, messages: history)
        let result = try await run(runtime, with: AgentTurnRequest(
            prompt: prompt,
            workingDirectory: workingDirectory,
            metadata: [
                "room_id": roomID.rawValue,
                "agent_id": agentID.rawValue,
            ]
        ), interactionHandler: interactionHandler)
        let responseID = try await store.append(AgentMessage(
            roomID: roomID,
            senderID: agentID,
            kind: .answer,
            body: result.finalMessage,
            mentions: responseMentions(
                addressedMessages: addressedMessages,
                agentID: agentID,
                additionalMentions: additionalResponseMentions
            ),
            causality: addressedMessages.map(\.id),
            metadata: result.sessionID.map { ["runtime_session_id": $0] } ?? [:]
        ))
        if let lastIncoming = addressedMessages.last {
            try await store.markRead(roomID: roomID, agentID: agentID, messageID: lastIncoming.id)
        }
        return responseID
    }

    @discardableResult
    public func runAvailableTurns(
        in roomID: RoomID,
        using runtimes: [AgentID: any AgentRuntime],
        topology: AgentMeshTopology? = nil,
        maxTurns: Int = 8,
        workingDirectory: URL? = nil,
        interactionHandler: (@Sendable (AgentID, AgentInteractionRequest) async throws -> AgentInteractionResponse)? = nil
    ) async throws -> [MessageID] {
        guard maxTurns > 0 else {
            return []
        }

        var responses: [MessageID] = []
        let orderedAgentIDs = runtimes.keys.sorted { $0.rawValue < $1.rawValue }

        while responses.count < maxTurns {
            var didRunTurn = false

            for agentID in orderedAgentIDs {
                guard responses.count < maxTurns else {
                    break
                }
                guard let runtime = runtimes[agentID] else {
                    continue
                }
                let cursor = try await store.readCursor(roomID: roomID, agentID: agentID)?.lastReadMessageID
                let pending = try await store.pendingMessages(
                    in: roomID,
                    after: cursor,
                    addressedTo: agentID,
                    excludingSenderID: agentID
                )
                guard !pending.isEmpty else {
                    continue
                }

                let agentInteractionHandler: (@Sendable (AgentInteractionRequest) async throws -> AgentInteractionResponse)?
                if let interactionHandler {
                    agentInteractionHandler = { request in
                        try await interactionHandler(agentID, request)
                    }
                } else {
                    agentInteractionHandler = nil
                }

                let responseID = try await runTurn(
                    for: agentID,
                    using: runtime,
                    in: roomID,
                    after: cursor,
                    timeout: .seconds(1),
                    workingDirectory: workingDirectory,
                    additionalResponseMentions: topology?.connectedAgentIDs(to: agentID) ?? [],
                    interactionHandler: agentInteractionHandler
                )
                responses.append(responseID)
                didRunTurn = true
            }

            guard didRunTurn else {
                break
            }
        }

        return responses
    }

    private func responseMentions(
        addressedMessages: [AgentMessage],
        agentID: AgentID,
        additionalMentions: [AgentID]
    ) -> [AgentID] {
        let mentions = Set(addressedMessages.map(\.senderID) + additionalMentions)
        return mentions
            .filter { $0 != agentID }
            .sorted { $0.rawValue < $1.rawValue }
    }

    private func run(
        _ runtime: any AgentRuntime,
        with request: AgentTurnRequest,
        interactionHandler: (@Sendable (AgentInteractionRequest) async throws -> AgentInteractionResponse)?
    ) async throws -> AgentTurnResult {
        var finalResult: AgentTurnResult?
        var latestAssistantMessage = ""
        let stream = await runtime.run(request)
        for try await event in stream {
            switch event {
            case .sessionStarted, .activity:
                break
            case .interactionRequested(let request):
                guard let interactionHandler else {
                    throw AgentTurnFailure("Agent interaction requested but no interaction handler was provided.")
                }
                let response = try await interactionHandler(request)
                try await runtime.respond(to: response)
            case .assistantDelta(let delta):
                latestAssistantMessage += delta
            case .assistantMessage(let message):
                latestAssistantMessage = message
            case .completed(let result):
                finalResult = result
            case .failed(let failure):
                throw failure
            }
        }
        if let finalResult {
            guard finalResult.finalMessage.isEmpty else {
                return finalResult
            }
            return AgentTurnResult(
                sessionID: finalResult.sessionID,
                finalMessage: latestAssistantMessage,
                usage: finalResult.usage
            )
        }
        return AgentTurnResult(sessionID: nil, finalMessage: latestAssistantMessage)
    }
}
