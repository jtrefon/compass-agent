import Foundation
import Testing
@testable import CompassAgent

@Suite("ToolExecutor")
struct ToolExecutorTests {
    private func makeExecutor() async -> (ToolExecutor, URL) {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("compass-agent-executor-\(UUID().uuidString)", isDirectory: true)
        try! FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try! Data("hello\nworld\n".utf8).write(to: root.appendingPathComponent("note.txt"))

        let containment = PathContainment(workspaceRoot: root)
        let registry = ToolRegistry(tools: [ReadFileTool(workspaceRoot: root)])
        let approval = ApprovalController()
        let executor = ToolExecutor(registry: registry, approval: approval, containment: containment)
        return (executor, root)
    }

    @Test("executes a valid read call")
    func executesRead() async {
        let (executor, _) = await makeExecutor()
        let call = ToolCall(
            id: "1",
            name: "read",
            arguments: .object(["path": .string("note.txt"), "start_line": .int(2)])
        )
        let result = await executor.execute(call, signal: AgentSignal())
        #expect(!result.isError)
        #expect(result.content.contains("world"))
    }

    @Test("rejects unknown tools, missing fields, and path escapes")
    func rejectsInvalidCalls() async {
        let (executor, _) = await makeExecutor()
        let signal = AgentSignal()

        let unknown = await executor.execute(
            ToolCall(id: "1", name: "rm", arguments: .object(["path": .string("note.txt")])),
            signal: signal
        )
        #expect(unknown.isError)

        let missing = await executor.execute(
            ToolCall(id: "2", name: "read", arguments: .object([:])),
            signal: signal
        )
        #expect(missing.isError)

        let escape = await executor.execute(
            ToolCall(id: "3", name: "read", arguments: .object(["path": .string("../outside.txt")])),
            signal: signal
        )
        #expect(escape.isError)
    }
}
