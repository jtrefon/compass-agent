@testable import CompassAgent
import Foundation
import Testing

@Suite("ConversationStore")
struct ConversationStoreTests {
    private func makeStore() -> (ConversationStore, URL) {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("compass-agent-store-\(UUID().uuidString)", isDirectory: true)
        return (ConversationStore(directory: directory), directory)
    }

    // spec: SPEC-004-AC1
    @Test("creating a conversation writes a decodable header record")
    func createWritesHeader() async throws {
        let (store, directory) = makeStore()
        let workspace = URL(fileURLWithPath: "/tmp/example-workspace")
        let id = try await store.createConversation(workspaceRoot: workspace, modelID: "test-model")
        let url = directory.appendingPathComponent("\(id.uuidString).jsonl")
        let data = try Data(contentsOf: url)
        let firstLine = data.split(separator: 0x0A).first.map { Data($0) } ?? Data()
        let header = try JSONDecoder().decode(ConversationStore.Header.self, from: firstLine)
        #expect(header.id == id)
        #expect(header.workspaceRoot == workspace.path)
        #expect(header.modelID == "test-model")
    }

    // spec: SPEC-004-AC2
    @Test("messages round-trip through append and load in order")
    func appendAndLoadRoundTrip() async throws {
        let (store, directory) = makeStore()
        let id = try await store.createConversation(
            workspaceRoot: URL(fileURLWithPath: "/tmp/example-workspace"),
            modelID: "test-model"
        )
        let messages = [
            ChatMessage(role: .user, content: "hello"),
            ChatMessage(
                role: .assistant,
                content: "calling tool",
                toolCalls: [ToolCall(id: "c1", name: "read", arguments: .object(["path": .string("a.txt")]))]
            ),
            ChatMessage(
                role: .tool,
                content: "",
                toolResult: ToolResult(toolCallID: "c1", toolName: "read", content: "x", isError: false)
            )
        ]
        for message in messages {
            try await store.append(message)
        }
        await store.close()

        let reopened = ConversationStore(directory: directory)
        let loaded = try await reopened.load(id)
        #expect(loaded == messages)
    }

    // spec: SPEC-004-AC3
    @Test("files without a valid header are rejected")
    func rejectsMissingHeader() async throws {
        let (store, directory) = makeStore()
        let id = UUID()
        let url = directory.appendingPathComponent("\(id.uuidString).jsonl")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try Data("not-a-header\n".utf8).write(to: url)

        do {
            _ = try await store.load(id)
            Issue.record("expected unreadableHeader")
        } catch let error as ConversationStore.StoreError {
            #expect(error.errorDescription?.contains("header") == true)
        }
    }
}
