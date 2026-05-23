import Foundation

public struct AgentRoomPromptBuilder: Sendable {

    public init() {}

    public func prompt(room: AgentRoom, recipientID: AgentID, messages: [AgentMessage]) -> String {
        let participants = room.participants
            .map { participant in
                "- \(participant.id.rawValue): \(participant.displayName) [\(participant.provider.label)]"
            }
            .joined(separator: "\n")

        let transcript = messages
            .map { message in
                let mentions = message.mentions.map(\.rawValue).joined(separator: ", ")
                let mentionText = mentions.isEmpty ? "" : " mentions=[\(mentions)]"
                return "[\(message.kind.rawValue)] \(message.senderID.rawValue)\(mentionText): \(message.body)"
            }
            .joined(separator: "\n")

        return """
        You are \(recipientID.rawValue), an agent participating in a shared room.

        Room:
        - id: \(room.id.rawValue)
        - title: \(room.title)
        - status: \(room.status.rawValue)

        Participants:
        \(participants)

        Responsibilities:
        - Read the transcript and respond only with the next useful contribution from your role.
        - Address unresolved questions or tasks directed at you.
        - State decisions only when the transcript supports them.
        - Keep the response concise and actionable.

        Transcript:
        \(transcript)
        """
    }
}

private extension AgentProvider {

    var label: String {
        switch self {
        case .codex:
            return "codex"
        case .claudeCode:
            return "claude-code"
        case .custom(let value):
            return value
        }
    }
}
