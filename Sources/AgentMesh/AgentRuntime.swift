import Foundation

public struct AgentTurnRequest: Sendable, Hashable {

    public var prompt: String
    public var workingDirectory: URL?
    public var metadata: [String: String]

    public init(
        prompt: String,
        workingDirectory: URL? = nil,
        metadata: [String: String] = [:]
    ) {
        self.prompt = prompt
        self.workingDirectory = workingDirectory
        self.metadata = metadata
    }
}

public enum AgentTurnEvent: Sendable, Hashable {
    case sessionStarted(AgentRuntimeSession)
    case activity(AgentRuntimeActivity)
    case interactionRequested(AgentInteractionRequest)
    case assistantDelta(String)
    case assistantMessage(String)
    case completed(AgentTurnResult)
    case failed(AgentTurnFailure)
}

public struct AgentRuntimeSession: Sendable, Hashable {

    public var provider: AgentProvider
    public var sessionID: String

    public init(provider: AgentProvider, sessionID: String) {
        self.provider = provider
        self.sessionID = sessionID
    }
}

public struct AgentRuntimeActivity: Sendable, Hashable {

    public var title: String
    public var detail: String?

    public init(title: String, detail: String? = nil) {
        self.title = title
        self.detail = detail
    }
}

public struct AgentInteractionRequest: Identifiable, Sendable, Hashable {

    public enum Kind: String, Sendable, Hashable {
        case permission
        case question
    }

    public var id: String
    public var kind: Kind
    public var title: String
    public var message: String
    public var details: [AgentInteractionDetail]
    public var options: [AgentInteractionOption]

    public init(
        id: String,
        kind: Kind,
        title: String,
        message: String,
        details: [AgentInteractionDetail] = [],
        options: [AgentInteractionOption]
    ) {
        self.id = id
        self.kind = kind
        self.title = title
        self.message = message
        self.details = details
        self.options = options
    }
}

public struct AgentInteractionDetail: Identifiable, Sendable, Hashable {

    public var id: String
    public var label: String
    public var value: String

    public init(id: String? = nil, label: String, value: String) {
        self.id = id ?? label
        self.label = label
        self.value = value
    }
}

public struct AgentInteractionOption: Identifiable, Sendable, Hashable {

    public enum Role: String, Sendable, Hashable {
        case primary
        case secondary
        case destructive
        case cancel
    }

    public var id: String
    public var title: String
    public var systemImage: String
    public var role: Role

    public init(
        id: String,
        title: String,
        systemImage: String,
        role: Role
    ) {
        self.id = id
        self.title = title
        self.systemImage = systemImage
        self.role = role
    }

    public static let allowOnce = AgentInteractionOption(
        id: "allow_once",
        title: "Allow Once",
        systemImage: "checkmark",
        role: .primary
    )

    public static let deny = AgentInteractionOption(
        id: "deny",
        title: "Deny",
        systemImage: "xmark",
        role: .destructive
    )

    public static let cancel = AgentInteractionOption(
        id: "cancel",
        title: "Cancel",
        systemImage: "xmark",
        role: .cancel
    )
}

public struct AgentInteractionResponse: Sendable, Hashable {

    public var requestID: String
    public var optionID: String
    public var message: String?
    public var metadata: [String: String]

    public init(
        requestID: String,
        optionID: String,
        message: String? = nil,
        metadata: [String: String] = [:]
    ) {
        self.requestID = requestID
        self.optionID = optionID
        self.message = message
        self.metadata = metadata
    }
}

public struct AgentTurnResult: Sendable, Hashable {

    public var sessionID: String?
    public var finalMessage: String
    public var usage: AgentUsage?

    public init(sessionID: String?, finalMessage: String, usage: AgentUsage? = nil) {
        self.sessionID = sessionID
        self.finalMessage = finalMessage
        self.usage = usage
    }
}

public struct AgentTurnFailure: Error, Sendable, Hashable {

    public var message: String

    public init(_ message: String) {
        self.message = message
    }
}

public struct AgentUsage: Sendable, Hashable {

    public var inputTokens: Int?
    public var outputTokens: Int?
    public var cachedInputTokens: Int?

    public init(inputTokens: Int? = nil, outputTokens: Int? = nil, cachedInputTokens: Int? = nil) {
        self.inputTokens = inputTokens
        self.outputTokens = outputTokens
        self.cachedInputTokens = cachedInputTokens
    }
}

public enum AgentInteractionResponseError: Error, Equatable, Sendable {
    case unsupported(AgentProvider)
    case noActiveInteraction(String)
}

public protocol AgentRuntime: Sendable {

    var provider: AgentProvider { get }

    func run(_ request: AgentTurnRequest) async -> AsyncThrowingStream<AgentTurnEvent, Error>

    func respond(to response: AgentInteractionResponse) async throws

    func cancel() async
}

public extension AgentRuntime {

    func respond(to response: AgentInteractionResponse) async throws {
        throw AgentInteractionResponseError.unsupported(provider)
    }
}
