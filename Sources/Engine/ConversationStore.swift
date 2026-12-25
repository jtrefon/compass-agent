import Foundation
import Darwin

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
        let base = directory ?? FileManager.default
            .urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Compass Agent/conversations", isDirectory: true)
        self.directory = base
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
    }

    func createConversation(workspaceRoot: URL, modelID: String) throws -> UUID {
        close()
        let id = UUID()
        let url = directory.appendingPathComponent("\(id.uuidString).jsonl")
        FileManager.default.createFile(atPath: url.path, contents: nil)
        let fd = open(url.path, O_WRONLY | O_APPEND | O_DSYNC | O_CLOEXEC, 0o600)
        guard fd >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        let header = Header(id: id, workspaceRoot: workspaceRoot.path, modelID: modelID, createdAt: Date())
        try append(header)
        return id
    }

    func append(_ message: ChatMessage) throws {
        try append(Record.message(message))
    }

    func load(_ id: UUID) throws -> [ChatMessage] {
        let url = directory.appendingPathComponent("\(id.uuidString).jsonl")
        let data = try Data(contentsOf: url)
        guard let firstNewline = data.firstIndex(of: 0x0A),
              let _ = try? JSONDecoder().decode(Header.self, from: data[..<firstNewline]) else {
            throw StoreError.unreadableHeader
        }
        let rest = data[(firstNewline + 1)...]
        return rest.split(separator: 0x0A).compactMap { line in
            try? JSONDecoder().decode(Record.self, from: Data(line)).message
        }
    }

    func close() {
        try? handle?.close()
        handle = nil
    }

    // MARK: - Private

    private enum Record: Codable {
        case message(ChatMessage)

        var message: ChatMessage? {
            if case .message(let value) = self { return value }
            return nil
        }
    }

    private func append<T: Encodable>(_ value: T) throws {
        guard let handle else { return }
        var data = try JSONEncoder().encode(value)
        data.append(0x0A)
        try handle.write(contentsOf: data)
    }
}
