import Darwin
import Foundation

public actor AgentRoomStore {

    public let rootURL: URL

    private let fileManager: FileManager
    private let encoder: JSONEncoder
    private let decoder: JSONDecoder

    public init(rootURL: URL, fileManager: FileManager = .default) {
        self.rootURL = rootURL
        self.fileManager = fileManager
        self.encoder = JSONEncoder.agentMeshEncoder
        self.decoder = JSONDecoder.agentMeshDecoder
    }

    public func create(_ room: AgentRoom) throws {
        let directory = roomDirectory(for: room.id)
        try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
        try write(room, to: directory.appendingPathComponent("room.json"))
        try ensureMessagesFileExists(for: room.id)
    }

    public func room(for id: RoomID) throws -> AgentRoom {
        let url = roomDirectory(for: id).appendingPathComponent("room.json")
        return try decoder.decode(AgentRoom.self, from: Data(contentsOf: url))
    }

    public func save(_ room: AgentRoom) throws {
        let directory = roomDirectory(for: room.id)
        try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
        try write(room, to: directory.appendingPathComponent("room.json"))
    }

    @discardableResult
    public func append(_ message: AgentMessage) throws -> MessageID {
        try withRoomLock(message.roomID) {
            try ensureMessagesFileExists(for: message.roomID)
            let url = messagesURL(for: message.roomID)
            let data = try encoder.encode(message) + Data([UInt8(ascii: "\n")])
            let handle = try FileHandle(forWritingTo: url)
            defer {
                handle.closeFile()
            }
            try handle.seekToEnd()
            try handle.write(contentsOf: data)

            var room = try room(for: message.roomID)
            room.updatedAt = max(room.updatedAt, message.createdAt)
            try save(room)
            return message.id
        }
    }

    public func messages(in roomID: RoomID) throws -> [AgentMessage] {
        let url = messagesURL(for: roomID)
        guard fileManager.fileExists(atPath: url.path(percentEncoded: false)) else {
            return []
        }
        let data = try Data(contentsOf: url)
        guard let content = String(data: data, encoding: .utf8) else {
            throw AgentRoomStoreError.invalidUTF8(url.path(percentEncoded: false))
        }
        return try content
            .split(separator: "\n")
            .map { line in
                guard let lineData = String(line).data(using: .utf8) else {
                    throw AgentRoomStoreError.invalidUTF8(url.path(percentEncoded: false))
                }
                return try decoder.decode(AgentMessage.self, from: lineData)
            }
    }

    public func messages(in roomID: RoomID, after messageID: MessageID?) throws -> [AgentMessage] {
        let allMessages = try messages(in: roomID)
        guard let messageID else {
            return allMessages
        }
        guard let index = allMessages.firstIndex(where: { $0.id == messageID }) else {
            return allMessages
        }
        let nextIndex = allMessages.index(after: index)
        guard nextIndex < allMessages.endIndex else {
            return []
        }
        return Array(allMessages[nextIndex...])
    }

    public func markRead(roomID: RoomID, agentID: AgentID, messageID: MessageID) throws {
        let directory = cursorsDirectory(for: roomID)
        try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
        let cursor = AgentReadCursor(agentID: agentID, roomID: roomID, lastReadMessageID: messageID, updatedAt: Date())
        try write(cursor, to: cursorURL(roomID: roomID, agentID: agentID))
    }

    public func readCursor(roomID: RoomID, agentID: AgentID) throws -> AgentReadCursor? {
        let url = cursorURL(roomID: roomID, agentID: agentID)
        guard fileManager.fileExists(atPath: url.path(percentEncoded: false)) else {
            return nil
        }
        return try decoder.decode(AgentReadCursor.self, from: Data(contentsOf: url))
    }

    public func waitForMessages(
        in roomID: RoomID,
        after messageID: MessageID? = nil,
        addressedTo agentID: AgentID? = nil,
        excludingSenderID excludedSenderID: AgentID? = nil,
        timeout: Duration = .seconds(30),
        pollingInterval: Duration = .milliseconds(250)
    ) async throws -> [AgentMessage] {
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: timeout)
        while clock.now < deadline {
            let filtered = try pendingMessages(
                in: roomID,
                after: messageID,
                addressedTo: agentID,
                excludingSenderID: excludedSenderID
            )
            if !filtered.isEmpty {
                return filtered
            }
            try await Task.sleep(for: pollingInterval)
        }
        throw AgentRoomStoreError.timedOut(roomID.rawValue)
    }

    public func pendingMessages(
        in roomID: RoomID,
        after messageID: MessageID? = nil,
        addressedTo agentID: AgentID? = nil,
        excludingSenderID excludedSenderID: AgentID? = nil
    ) throws -> [AgentMessage] {
        let candidates = try messages(in: roomID, after: messageID)
        return candidates.filter { message in
            if let excludedSenderID, message.senderID == excludedSenderID {
                return false
            }
            guard let agentID else {
                return true
            }
            return message.mentions.isEmpty || message.mentions.contains(agentID)
        }
    }

    private func ensureMessagesFileExists(for roomID: RoomID) throws {
        let directory = roomDirectory(for: roomID)
        try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = messagesURL(for: roomID)
        if !fileManager.fileExists(atPath: url.path(percentEncoded: false)) {
            try Data().write(to: url, options: [.atomic])
        }
    }

    private func write<Value: Encodable>(_ value: Value, to url: URL) throws {
        let data = try encoder.encode(value)
        try data.write(to: url, options: [.atomic])
    }

    private func roomDirectory(for roomID: RoomID) -> URL {
        rootURL
            .appendingPathComponent("rooms", isDirectory: true)
            .appendingPathComponent(roomID.filesystemName, isDirectory: true)
    }

    private func messagesURL(for roomID: RoomID) -> URL {
        roomDirectory(for: roomID).appendingPathComponent("messages.jsonl")
    }

    private func cursorsDirectory(for roomID: RoomID) -> URL {
        roomDirectory(for: roomID).appendingPathComponent("cursors", isDirectory: true)
    }

    private func cursorURL(roomID: RoomID, agentID: AgentID) -> URL {
        cursorsDirectory(for: roomID).appendingPathComponent("\(agentID.filesystemName).json")
    }

    private func lockURL(for roomID: RoomID) -> URL {
        roomDirectory(for: roomID).appendingPathComponent(".lock")
    }

    private func withRoomLock<Value>(_ roomID: RoomID, perform body: () throws -> Value) throws -> Value {
        let directory = roomDirectory(for: roomID)
        try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
        let lockPath = lockURL(for: roomID).path(percentEncoded: false)
        let descriptor = open(lockPath, O_CREAT | O_RDWR, S_IRUSR | S_IWUSR)
        guard descriptor >= 0 else {
            throw AgentRoomStoreError.lockFailed(lockPath)
        }
        defer {
            flock(descriptor, LOCK_UN)
            close(descriptor)
        }
        guard flock(descriptor, LOCK_EX) == 0 else {
            throw AgentRoomStoreError.lockFailed(lockPath)
        }
        return try body()
    }
}

private extension AgentID {

    var filesystemName: String {
        rawValue.agentMeshFilesystemName
    }
}

private extension RoomID {

    var filesystemName: String {
        rawValue.agentMeshFilesystemName
    }
}

private extension String {

    var agentMeshFilesystemName: String {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_."))
        return addingPercentEncoding(withAllowedCharacters: allowed) ?? UUID().uuidString
    }
}

public struct AgentReadCursor: Sendable, Codable, Hashable {

    public var agentID: AgentID
    public var roomID: RoomID
    public var lastReadMessageID: MessageID
    public var updatedAt: Date

    public init(agentID: AgentID, roomID: RoomID, lastReadMessageID: MessageID, updatedAt: Date) {
        self.agentID = agentID
        self.roomID = roomID
        self.lastReadMessageID = lastReadMessageID
        self.updatedAt = updatedAt
    }
}

public enum AgentRoomStoreError: Error, Equatable, Sendable {
    case invalidUTF8(String)
    case timedOut(String)
    case lockFailed(String)
}

private extension JSONEncoder {

    static var agentMeshEncoder: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys]
        return encoder
    }
}

private extension JSONDecoder {

    static var agentMeshDecoder: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }
}
