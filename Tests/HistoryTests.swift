@testable import CompassAgent
import Foundation
import Testing

@MainActor
struct HistoryTests {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)

    // spec: SPEC-011-AC1
    // spec: SPEC-011-AC2
    // spec: SPEC-011-AC3
    // spec: SPEC-015-AC1
    // spec: SPEC-015-AC2
    @Test func resume() async throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = ConversationStore(directory: directory)
        let history = WorkspaceHistory(root: directory, model: "test", store: store, diagnostics: Diagnostics(directory: directory))
        let first = ChatMessage(role: .user, content: "Opening question")
        try await history.save([first])
        let response = ChatMessage(role: .assistant, content: "Answer")
        try await history.save([first, response])
        let rows = try await store.list(workspace: directory)
        #expect(rows.map(\.title) == ["Opening question"])
        #expect(try await store.load(#require(rows.first).id) == [first, response])
        #expect(try await store.list(workspace: directory.deletingLastPathComponent()).isEmpty)
        let restored = WorkspaceHistory(root: directory, model: "test", store: store, diagnostics: Diagnostics(directory: directory))
        #expect(try await restored.restore() == [first, response])
    }

    // spec: SPEC-011-AC4
    // spec: SPEC-015-AC3
    // spec: SPEC-015-AC4
    @Test func brokenTail() async throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = ConversationStore(directory: directory)
        let history = WorkspaceHistory(root: directory, model: "test", store: store, diagnostics: Diagnostics(directory: directory))
        #expect(try await history.restore().isEmpty)
        try await history.save([ChatMessage(role: .user, content: "hello")])
        let row = try #require(try await store.list(workspace: directory).first)
        let file = directory.appendingPathComponent(row.id.uuidString + ".jsonl")
        var data = try Data(contentsOf: file)
        data.append(Data("{bad".utf8))
        try data.write(to: file)
        #expect(try await history.restore().count == 1)
        #expect(try String(contentsOf: directory.appendingPathComponent("trace.ndjson"), encoding: .utf8).contains("truncated"))
        try await history.delete(row.id)
        #expect(!FileManager.default.fileExists(atPath: file.path))
    }
}
