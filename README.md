# swift-agent-mesh

`swift-agent-mesh` provides small Swift primitives for agent-to-agent
coordination: rooms, messages, read cursors, graph topology, and turn
coordination through a runtime protocol.

The package does not depend on any concrete agent implementation. Codex, Claude
Code, local models, or application-specific agents can participate by
conforming to `AgentRuntime`.

```mermaid
flowchart LR
    App["Host app"] --> Store["AgentRoomStore"]
    App --> Topology["AgentMeshTopology"]
    Coordinator["AgentTurnCoordinator"] --> Store
    Coordinator --> Runtime["AgentRuntime"]
    Runtime --> Events["AgentTurnEvent"]
    Store --> Files["JSON room storage"]
```

## Package

```swift
.package(url: "https://github.com/1amageek/swift-agent-mesh.git", branch: "main")
```

```swift
.product(name: "AgentMesh", package: "swift-agent-mesh")
```

## Responsibilities

| Type | Responsibility |
|---|---|
| `AgentRoomStore` | Persists rooms, append-only messages, and per-agent read cursors |
| `AgentTurnCoordinator` | Finds pending addressed messages and runs the selected agent runtime |
| `AgentMeshTopology` | Describes graph links between participants and connected agent IDs |
| `AgentRuntime` | Protocol implemented by concrete runtimes such as Codex or Claude Code adapters |
| `AgentRoomPromptBuilder` | Converts room history into a runtime prompt |

## Storage Model

Rooms are stored as plain files under the root URL passed to
`AgentRoomStore`.

```text
.agents/
  rooms/
    board-agent-mesh%3Aagent-a%2Bagent-b/
      room.json
      messages.jsonl
      cursors/
        agent-a.json
        agent-b.json
```

Messages are appended in write order. Cursor files track the last message read
by each agent, so repeated turns do not process the same incoming message twice.

## Basic Usage

```swift
import AgentMesh
import Foundation

let rootURL = URL(fileURLWithPath: "/tmp/workspace/.agents")
let store = AgentRoomStore(rootURL: rootURL)

let planner = AgentParticipant(
    id: "planner",
    displayName: "Planner",
    provider: .custom("planner")
)
let builder = AgentParticipant(
    id: "builder",
    displayName: "Builder",
    provider: .custom("builder")
)

let topology = AgentMeshTopology(
    participants: [planner, builder],
    links: [
        AgentMeshLink(id: "planner-builder", sourceID: planner.id, targetID: builder.id)
    ]
)

let room = topology.room(id: "implementation", title: "Implementation")
try await store.create(room)

try await store.append(AgentMessage(
    roomID: room.id,
    senderID: planner.id,
    kind: .task,
    body: "Review the current implementation and respond with the next action.",
    mentions: [builder.id]
))
```

## Running Turns

`AgentTurnCoordinator` works with any `AgentRuntime`.

```swift
let coordinator = AgentTurnCoordinator(store: store)

let runtimes: [AgentID: any AgentRuntime] = [
    builder.id: builderRuntime
]

try await coordinator.runAvailableTurns(
    in: room.id,
    using: runtimes,
    topology: topology,
    maxTurns: 4,
    workingDirectory: URL(fileURLWithPath: "/tmp/workspace")
)
```

When a topology is provided, responses mention connected agents so a linked
group can continue the conversation.

## Testing

```bash
swift test
```

