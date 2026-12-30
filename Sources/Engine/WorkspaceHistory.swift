import Foundation

@MainActor
final class WorkspaceHistory {
    let root: URL
    private let model: String
    private let store: ConversationStore
    private let diagnostics: Diagnostics
    private(set) var current: UUID?
    private var persisted = 0

    init(root: URL, model: String, store: ConversationStore, diagnostics: Diagnostics) {
        self.root = root
        self.model = model
        self.store = store
        self.diagnostics = diagnostics
    }

    func rows() async throws -> [ConversationStore.Row] {
        try await store.list(workspace: root)
    }

    func restore(_ selection: UUID? = nil) async throws -> [ChatMessage] {
        let rows = try await rows()
        guard let id = selection ?? rows.first?.id else { return [] }
        let (messages, truncated) = try await store.resume(id, workspace: root)
        if truncated { await diagnostics.record(.init(kind: "history", message: "truncated tail recovered")) }
        current = id
        persisted = messages.count
        return messages
    }

    func save(_ messages: [ChatMessage]) async throws {
        if current == nil { current = try await store.createConversation(workspaceRoot: root, modelID: model) }
        for item in messages.dropFirst(persisted) {
            try await store.append(item)
            persisted += 1
        }
    }

    func reset() {
        current = nil
        persisted = 0
    }

    func delete(_ id: UUID) async throws {
        try await store.remove(id, workspace: root)
        if current == id { reset() }
    }
}
