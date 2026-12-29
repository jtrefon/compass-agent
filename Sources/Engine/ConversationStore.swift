import Darwin
import Foundation

/// Append-only JSONL conversation persistence in Application Support.
/// One file descriptor per store, `O_APPEND | O_DSYNC` — no sidecars or id mapping.
actor ConversationStore {
    enum StoreError: Error, LocalizedError {
        case unreadableHeader

        var errorDescription: String? {
            switch self {
            case .unreadableHeader: "Conversation file is missing its header."
            }
        }
    }

    struct Header: Codable, Sendable {
        let id: UUID
        let workspaceRoot: String
        let modelID: String
        let createdAt: Date
    }

    private let directory: URL
    private var handle: FileHandle?

    init(directory: URL? = nil) {
        let base = directory ?? AppSupport.directory("conversations")
        self.directory = base
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
    }

    func createConversation(workspaceRoot: URL, modelID: String) throws -> UUID {
        close()
        let id = UUID()
        let url = directory.appendingPathComponent("\(id.uuidString).jsonl")
        FileManager.default.createFile(atPath: url.path, contents: nil)
        let descriptor = open(url.path, O_WRONLY | O_APPEND | O_DSYNC | O_CLOEXEC, 0o600)
        guard descriptor >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        handle = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
        let header = Header(id: id, workspaceRoot: workspaceRoot.path, modelID: modelID, createdAt: Date())
        try append(header)
        return id
    }

    func append(_ message: ChatMessage) throws {
        var plain = message
        plain.context = nil
        try append(Record.message(plain))
        if let context = message.context { try append(Record.ledger(message.id, context)) }
    }

    struct Row: Identifiable, Sendable {
        let id: UUID
        let title: String
        let updated: Date
    }

    private func file(_ id: UUID) -> URL {
        directory.appendingPathComponent(id.uuidString + ".jsonl")
    }

    func list(workspace: URL) throws -> [Row] {
        let files = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.contentModificationDateKey])
        return try files.filter { $0.pathExtension == "jsonl" }.compactMap { url -> Row? in
            guard let id = UUID(uuidString: url.deletingPathExtension().lastPathComponent) else { return nil }
            let snapshot = try read(id)
            let header = snapshot.header
            guard header.workspaceRoot == workspace.path else { return nil }
            let title = snapshot.messages.first { $0.role == .user }?.content.prefix(70) ?? "New chat"
            let updated = try url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
            return Row(id: id, title: String(title), updated: updated ?? header.createdAt)
        }.sorted { $0.updated > $1.updated }
    }

    func load(_ id: UUID) throws -> [ChatMessage] {
        try read(id).messages
    }

    private struct Snapshot {
        let header: Header
        let messages: [ChatMessage]
        let offset: Int
    }

    private func read(_ id: UUID) throws -> Snapshot {
        let data = try Data(contentsOf: file(id))
        guard let newline = data.firstIndex(of: 10),
              let header = try? JSONDecoder().decode(Header.self, from: data[..<newline]), header.id == id
        else { throw StoreError.unreadableHeader }
        var offset = newline + 1
        var messages: [ChatMessage] = []
        while let end = data[offset...].firstIndex(of: 10) {
            let record = try JSONDecoder().decode(Record.self, from: data[offset ..< end])
            switch record {
            case let .message(item): messages.append(item)
            case let .ledger(id, context):
                guard let last = messages.indices.last, messages[last].id == id else { throw StoreError.unreadableHeader }
                messages[last].context = context
            }
            offset = end + 1
        }
        return Snapshot(header: header, messages: messages, offset: offset)
    }

    func resume(_ id: UUID, workspace: URL) throws -> ([ChatMessage], Bool) {
        let snapshot = try read(id)
        let offset = snapshot.offset
        guard snapshot.header.workspaceRoot == workspace.path else { throw StoreError.unreadableHeader }
        close()
        let descriptor = open(file(id).path, O_WRONLY | O_APPEND | O_DSYNC | O_CLOEXEC | O_NOFOLLOW)
        guard descriptor >= 0 else { throw StoreError.unreadableHeader }
        let output = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
        let damaged = try output.seekToEnd() > offset
        if damaged { try output.truncate(atOffset: UInt64(offset)) }
        handle = output
        return (snapshot.messages, damaged)
    }

    func remove(_ id: UUID, workspace: URL) throws {
        guard try read(id).header.workspaceRoot == workspace.path else { throw StoreError.unreadableHeader }
        try FileManager.default.removeItem(at: file(id))
    }

    func close() {
        try? handle?.close()
        handle = nil
    }

    // MARK: - Private

    private enum Record: Codable {
        case message(ChatMessage)

        case ledger(UUID, TurnContext)
    }

    private func append(_ value: some Encodable) throws {
        guard let handle else { return }
        var data = try JSONEncoder().encode(value)
        data.append(0x0A)
        try handle.write(contentsOf: data)
    }
}
