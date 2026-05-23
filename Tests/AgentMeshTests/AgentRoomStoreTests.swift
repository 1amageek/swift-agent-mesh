import Foundation
import Testing
@testable import AgentMesh

@Suite("AgentRoomStore")
struct AgentRoomStoreTests {

    @Test("group room stores messages and per-agent cursors")
    func groupRoomStoresMessagesAndCursors() async throws {
        let folder = try TemporaryFolder()
        defer {
            folder.recordCleanup()
        }
        let store = AgentRoomStore(rootURL: folder.url)
        let codex = AgentParticipant(id: "codex.worker", displayName: "Codex Worker", provider: .codex)
        let claude = AgentParticipant(id: "claude.reviewer", displayName: "Claude Reviewer", provider: .claudeCode)
        let planner = AgentParticipant(id: "planner", displayName: "Planner", provider: .custom("planner"))
        let room = AgentRoom(id: "implementation", title: "Implementation", participants: [codex, claude, planner])

        try await store.create(room)
        let firstID = try await store.append(AgentMessage(
            roomID: room.id,
            senderID: planner.id,
            kind: .question,
            body: "Review the implementation plan.",
            mentions: [codex.id, claude.id]
        ))
        _ = try await store.append(AgentMessage(
            roomID: room.id,
            senderID: codex.id,
            kind: .answer,
            body: "The plan is actionable.",
            mentions: [planner.id],
            causality: [firstID]
        ))

        let messages = try await store.messages(in: room.id)
        #expect(messages.count == 2)
        #expect(messages[0].mentions == [codex.id, claude.id])

        try await store.markRead(roomID: room.id, agentID: codex.id, messageID: firstID)
        let cursor = try await store.readCursor(roomID: room.id, agentID: codex.id)
        #expect(cursor?.lastReadMessageID == firstID)
    }

    @Test("wait returns messages addressed to an agent")
    func waitReturnsAddressedMessages() async throws {
        let folder = try TemporaryFolder()
        defer {
            folder.recordCleanup()
        }
        let store = AgentRoomStore(rootURL: folder.url)
        let codex = AgentParticipant(id: "codex.worker", displayName: "Codex Worker", provider: .codex)
        let claude = AgentParticipant(id: "claude.reviewer", displayName: "Claude Reviewer", provider: .claudeCode)
        let room = AgentRoom(id: "review", title: "Review", participants: [codex, claude])
        try await store.create(room)

        Task {
            try await Task.sleep(for: .milliseconds(100))
            _ = try await store.append(AgentMessage(
                roomID: room.id,
                senderID: claude.id,
                body: "Please inspect this diff.",
                mentions: [codex.id]
            ))
        }

        let messages = try await store.waitForMessages(
            in: room.id,
            addressedTo: codex.id,
            timeout: .seconds(2),
            pollingInterval: .milliseconds(25)
        )
        #expect(messages.count == 1)
        #expect(messages[0].senderID == claude.id)
    }

    @Test("wait can exclude messages sent by the receiving agent")
    func waitExcludesSender() async throws {
        let folder = try TemporaryFolder()
        defer {
            folder.recordCleanup()
        }
        let store = AgentRoomStore(rootURL: folder.url)
        let worker = AgentParticipant(id: "worker", displayName: "Worker", provider: .custom("mock"))
        let reviewer = AgentParticipant(id: "reviewer", displayName: "Reviewer", provider: .custom("mock"))
        let room = AgentRoom(id: "self-filter", title: "Self Filter", participants: [worker, reviewer])
        try await store.create(room)
        _ = try await store.append(AgentMessage(
            roomID: room.id,
            senderID: worker.id,
            body: "Broadcast from self."
        ))
        _ = try await store.append(AgentMessage(
            roomID: room.id,
            senderID: reviewer.id,
            body: "Broadcast from another participant."
        ))

        let messages = try await store.waitForMessages(
            in: room.id,
            addressedTo: worker.id,
            excludingSenderID: worker.id,
            timeout: .seconds(1),
            pollingInterval: .milliseconds(25)
        )

        #expect(messages.count == 1)
        #expect(messages[0].senderID == reviewer.id)
    }

    @Test("turn coordinator routes addressed messages through a runtime")
    func turnCoordinatorRoutesAddressedMessagesThroughRuntime() async throws {
        let folder = try TemporaryFolder()
        defer {
            folder.recordCleanup()
        }
        let store = AgentRoomStore(rootURL: folder.url)
        let codex = AgentParticipant(id: "codex.worker", displayName: "Codex Worker", provider: .codex)
        let claude = AgentParticipant(id: "claude.reviewer", displayName: "Claude Reviewer", provider: .claudeCode)
        let room = AgentRoom(id: "coordination", title: "Coordination", participants: [codex, claude])
        try await store.create(room)
        let questionID = try await store.append(AgentMessage(
            roomID: room.id,
            senderID: claude.id,
            kind: .question,
            body: "Please produce the implementation summary.",
            mentions: [codex.id]
        ))

        let coordinator = AgentTurnCoordinator(store: store)
        let responseID = try await coordinator.runTurn(
            for: codex.id,
            using: MockRuntime(finalMessage: "Implementation summary is ready."),
            in: room.id,
            timeout: .seconds(2)
        )

        let messages = try await store.messages(in: room.id)
        #expect(messages.count == 2)
        #expect(messages[1].id == responseID)
        #expect(messages[1].causality == [questionID])
        #expect(messages[1].mentions == [claude.id])
    }

    @Test("turn coordinator accumulates assistant deltas when no final message event is emitted")
    func turnCoordinatorAccumulatesDeltas() async throws {
        let folder = try TemporaryFolder()
        defer {
            folder.recordCleanup()
        }
        let store = AgentRoomStore(rootURL: folder.url)
        let worker = AgentParticipant(id: "worker", displayName: "Worker", provider: .custom("mock"))
        let requester = AgentParticipant(id: "requester", displayName: "Requester", provider: .custom("mock"))
        let room = AgentRoom(id: "delta", title: "Delta", participants: [worker, requester])
        try await store.create(room)
        _ = try await store.append(AgentMessage(
            roomID: room.id,
            senderID: requester.id,
            kind: .question,
            body: "Stream the answer.",
            mentions: [worker.id]
        ))

        let coordinator = AgentTurnCoordinator(store: store)
        _ = try await coordinator.runTurn(
            for: worker.id,
            using: MockRuntime(events: [
                .assistantDelta("Hel"),
                .assistantDelta("lo"),
                .completed(AgentTurnResult(sessionID: nil, finalMessage: "")),
            ]),
            in: room.id,
            timeout: .seconds(2)
        )

        let messages = try await store.messages(in: room.id)
        #expect(messages[1].body == "Hello")
    }

    @Test("turn coordinator forwards interaction responses to the runtime")
    func turnCoordinatorForwardsInteractionResponse() async throws {
        let folder = try TemporaryFolder()
        defer {
            folder.recordCleanup()
        }
        let store = AgentRoomStore(rootURL: folder.url)
        let worker = AgentParticipant(id: "worker", displayName: "Worker", provider: .custom("mock"))
        let requester = AgentParticipant(id: "requester", displayName: "Requester", provider: .custom("mock"))
        let room = AgentRoom(id: "interaction", title: "Interaction", participants: [worker, requester])
        try await store.create(room)
        _ = try await store.append(AgentMessage(
            roomID: room.id,
            senderID: requester.id,
            kind: .question,
            body: "Ask for approval.",
            mentions: [worker.id]
        ))
        let runtime = InteractiveRuntime()
        let coordinator = AgentTurnCoordinator(store: store)

        _ = try await coordinator.runTurn(
            for: worker.id,
            using: runtime,
            in: room.id,
            timeout: .seconds(2),
            interactionHandler: { request in
                AgentInteractionResponse(requestID: request.id, optionID: "allow_once")
            }
        )

        let responses = await runtime.recordedResponses()
        #expect(responses == [
            AgentInteractionResponse(requestID: "approval-1", optionID: "allow_once")
        ])
    }

    @Test("turn coordinator uses read cursors when no explicit after message is supplied")
    func turnCoordinatorUsesReadCursor() async throws {
        let folder = try TemporaryFolder()
        defer {
            folder.recordCleanup()
        }
        let store = AgentRoomStore(rootURL: folder.url)
        let codex = AgentParticipant(id: "codex.worker", displayName: "Codex Worker", provider: .codex)
        let claude = AgentParticipant(id: "claude.reviewer", displayName: "Claude Reviewer", provider: .claudeCode)
        let room = AgentRoom(id: "cursor-room", title: "Cursor Room", participants: [codex, claude])
        try await store.create(room)
        _ = try await store.append(AgentMessage(
            roomID: room.id,
            senderID: claude.id,
            body: "Please answer once.",
            mentions: [codex.id]
        ))

        let coordinator = AgentTurnCoordinator(store: store)
        _ = try await coordinator.runAvailableTurns(
            in: room.id,
            using: [codex.id: MockRuntime(finalMessage: "Answered once.")],
            maxTurns: 1
        )
        _ = try await coordinator.runAvailableTurns(
            in: room.id,
            using: [codex.id: MockRuntime(finalMessage: "Should not run.")],
            maxTurns: 1
        )

        let messages = try await store.messages(in: room.id)
        #expect(messages.count == 2)
        #expect(messages.last?.body == "Answered once.")
    }

    @Test("connected agents can exchange turns in one room")
    func connectedAgentsExchangeTurns() async throws {
        let folder = try TemporaryFolder()
        defer {
            folder.recordCleanup()
        }
        let store = AgentRoomStore(rootURL: folder.url)
        let codex = AgentParticipant(id: "codex.worker", displayName: "Codex Worker", provider: .codex)
        let claude = AgentParticipant(id: "claude.reviewer", displayName: "Claude Reviewer", provider: .claudeCode)
        let topology = AgentMeshTopology(
            participants: [codex, claude],
            links: [
                AgentMeshLink(id: "edge-1", sourceID: codex.id, targetID: claude.id)
            ]
        )
        let room = topology.room(id: "agent-edge-room", title: "Agent Edge Room")
        try await store.create(room)
        _ = try await store.append(AgentMessage(
            roomID: room.id,
            senderID: claude.id,
            kind: .question,
            body: "Review this implementation.",
            mentions: [codex.id]
        ))

        let coordinator = AgentTurnCoordinator(store: store)
        _ = try await coordinator.runAvailableTurns(
            in: room.id,
            using: [
                codex.id: MockRuntime(finalMessage: "Codex response."),
                claude.id: MockRuntime(finalMessage: "Claude response."),
            ],
            maxTurns: 2
        )

        let messages = try await store.messages(in: room.id)
        #expect(messages.map(\.body) == [
            "Review this implementation.",
            "Codex response.",
            "Claude response.",
        ])
        #expect(topology.connectedAgentIDs(to: codex.id) == [claude.id])
    }

    @Test("room and agent identifiers are safe when used as filesystem names")
    func filesystemSafeIdentifiers() async throws {
        let folder = try TemporaryFolder()
        defer {
            folder.recordCleanup()
        }
        let store = AgentRoomStore(rootURL: folder.url)
        let agent = AgentParticipant(id: "agent/one", displayName: "Agent One", provider: .custom("mock"))
        let room = AgentRoom(id: "room/../unsafe", title: "Unsafe Names", participants: [agent])

        try await store.create(room)
        let messageID = try await store.append(AgentMessage(
            roomID: room.id,
            senderID: agent.id,
            body: "Stored safely."
        ))
        try await store.markRead(roomID: room.id, agentID: agent.id, messageID: messageID)

        let messages = try await store.messages(in: room.id)
        let cursor = try await store.readCursor(roomID: room.id, agentID: agent.id)
        #expect(messages.count == 1)
        #expect(cursor?.lastReadMessageID == messageID)
    }
}

private struct TemporaryFolder {

    let url: URL

    init() throws {
        url = FileManager.default.temporaryDirectory
            .appendingPathComponent("AgentMeshTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    }

    func recordCleanup() {
        do {
            try FileManager.default.removeItem(at: url)
        } catch {
            Issue.record("Failed to clean temporary folder: \(error)")
        }
    }
}

private struct MockRuntime: AgentRuntime {

    let provider: AgentProvider = .custom("mock")
    var finalMessage: String?
    var events: [AgentTurnEvent]?

    init(finalMessage: String) {
        self.finalMessage = finalMessage
        self.events = nil
    }

    init(events: [AgentTurnEvent]) {
        self.finalMessage = nil
        self.events = events
    }

    func run(_ request: AgentTurnRequest) async -> AsyncThrowingStream<AgentTurnEvent, Error> {
        AsyncThrowingStream { continuation in
            if let events {
                for event in events {
                    continuation.yield(event)
                }
                continuation.finish()
                return
            }
            let message = finalMessage ?? ""
            continuation.yield(.assistantMessage(message))
            continuation.yield(.completed(AgentTurnResult(sessionID: "mock-session", finalMessage: message)))
            continuation.finish()
        }
    }

    func cancel() async {}
}

private actor InteractiveRuntime: AgentRuntime {

    nonisolated let provider: AgentProvider = .custom("interactive-mock")
    private var responses: [AgentInteractionResponse] = []

    func run(_ request: AgentTurnRequest) async -> AsyncThrowingStream<AgentTurnEvent, Error> {
        AsyncThrowingStream { continuation in
            continuation.yield(.interactionRequested(AgentInteractionRequest(
                id: "approval-1",
                kind: .permission,
                title: "Approval Required",
                message: "Approve the action.",
                options: [.allowOnce, .deny]
            )))
            continuation.yield(.completed(AgentTurnResult(sessionID: nil, finalMessage: "Approved.")))
            continuation.finish()
        }
    }

    func respond(to response: AgentInteractionResponse) async throws {
        responses.append(response)
    }

    func cancel() async {}

    func recordedResponses() -> [AgentInteractionResponse] {
        responses
    }
}
