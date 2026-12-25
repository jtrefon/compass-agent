import Foundation
import Testing
@testable import CompassAgent

/// Deterministic provider: no weights, no network. Mirrors the role of `MLXScriptedLM` in engine tests.
private actor ScriptedProvider: ModelProvider {
    let calls: [[ToolCall]]

    private var callIndex = 0

    init(calls: [[ToolCall]]) { self.calls = calls }

    func stream(
        messages: [ChatMessage],
        tools: [ToolDefinition],
        signal: AgentSignal
    ) -> AsyncThrowingStream<ModelEvent, Error> {
        let index = callIndex
        callIndex += 1
        return AsyncThrowingStream { continuation in
            Task {
                if index < calls.count {
                    continuation.yield(.toolCalls(calls[index]))
                    continuation.yield(.completed(TokenUsage(inputTokens: 10, outputTokens: 5)))
                } else {
                    continuation.yield(.textDelta("Done."))
                    continuation.yield(.completed(TokenUsage(inputTokens: 20, outputTokens: 2)))
                }
                continuation.finish()
            }
        }
    }
}

@Suite("AgentLoop")
struct AgentLoopTests {
    @Test("single loop executes tool calls then returns a final answer")
    func executesToolsThenAnswers() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("compass-agent-loop-\(UUID().uuidString)", isDirectory: true)
        try! FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try! Data("alpha\nbeta\n".utf8).write(to: root.appendingPathComponent("sample.txt"))

        let call = ToolCall(
            id: "call-1",
            name: "read",
            arguments: .object(["path": .string("sample.txt")])
        )
        let provider = ScriptedProvider(calls: [[call]])
        let registry = ToolRegistry(tools: [ReadFileTool(workspaceRoot: root)])
        let executor = ToolExecutor(
            registry: registry,
            approval: ApprovalController(),
            containment: PathContainment(workspaceRoot: root)
        )
        let loop = AgentLoop(provider: provider, registry: registry, executor: executor)

        let transcript = try await loop.run(
            messages: [ChatMessage(role: .user, content: "Read sample.txt")],
            signal: AgentSignal()
        )

        #expect(transcript.count == 4)
        #expect(transcript[1].toolCalls == [call])
        #expect(transcript[2].toolResult?.content.contains("beta") == true)
        #expect(transcript[3].content == "Done.")
    }
}
