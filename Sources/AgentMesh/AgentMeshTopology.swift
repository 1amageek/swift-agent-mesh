import Foundation

public struct AgentMeshTopology: Sendable, Hashable, Codable {

    public var participants: [AgentParticipant]
    public var links: [AgentMeshLink]

    public init(participants: [AgentParticipant], links: [AgentMeshLink] = []) {
        self.participants = participants
        self.links = links
    }

    public func connectedAgentIDs(to agentID: AgentID) -> [AgentID] {
        var result: [AgentID] = []
        for link in links {
            if link.sourceID == agentID {
                result.append(link.targetID)
            } else if link.isBidirectional, link.targetID == agentID {
                result.append(link.sourceID)
            }
        }
        return Array(Set(result)).sorted { $0.rawValue < $1.rawValue }
    }

    public func room(id: RoomID, title: String, metadata: [String: String] = [:]) -> AgentRoom {
        AgentRoom(id: id, title: title, participants: participants, metadata: metadata)
    }
}

public struct AgentMeshLink: Sendable, Hashable, Codable, Identifiable {

    public var id: String
    public var sourceID: AgentID
    public var targetID: AgentID
    public var isBidirectional: Bool
    public var metadata: [String: String]

    public init(
        id: String,
        sourceID: AgentID,
        targetID: AgentID,
        isBidirectional: Bool = true,
        metadata: [String: String] = [:]
    ) {
        self.id = id
        self.sourceID = sourceID
        self.targetID = targetID
        self.isBidirectional = isBidirectional
        self.metadata = metadata
    }
}
