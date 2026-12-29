@testable import CompassAgent
import Foundation
import Testing

/// Deterministic provider: no weights, no network. Mirrors the role of `MLXScriptedLM` in engine tests.
private actor ScriptedProvider: ModelProvider {
    let calls: [[ToolCall]]
    private var callIndex = 0
    private(set) var streamCount = 0

    init(calls: [[ToolCall]]) { self.calls = calls }

    func stream(
        messages: [ChatMessage],
        tools: [ToolDefinition],
        signal: AgentSignal
    ) -> AsyncThrowingStream<ModelEvent, Error> {
        let index = callIndex
        callIndex += 1
        streamCount += 1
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

/// Provider that always emits the same tool call, to exercise caps and cancellation.
private actor LoopingProvider: ModelProvider {
    let call: ToolCall
    private(set) var streamCount = 0

    init(call: ToolCall) { self.call = call }

    func stream(
        messages: [ChatMessage],
        tools: [ToolDefinition],
        signal: AgentSignal
    ) -> AsyncThrowingStream<ModelEvent, Error> {
        streamCount += 1
        let call = self.call
        return AsyncThrowingStream { continuation in
            Task {
                continuation.yield(.toolCalls([call]))
                continuation.yield(.completed(TokenUsage()))
                continuation.finish()
            }
        }
    }
}

@Suite("AgentLoop")
struct AgentLoopTests {
    private func makeHarness(
        provider: any ModelProvider,
        maxIterations: Int = AgentLoop.defaultMaxIterations, limits: RunLimits = RunLimits()
    ) async throws -> (AgentLoop, URL) {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("compass-agent-loop-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try Data("alpha\nbeta\n".utf8).write(to: root.appendingPathComponent("sample.txt"))

        let registry = ToolRegistry(tools: [ReadFileTool(workspaceRoot: root)])
        let executor = ToolExecutor(
            registry: registry,
            approval: ApprovalController(),
            containment: PathContainment(workspaceRoot: root)
        )
        let loop = AgentLoop(
            provider: provider,
            registry: registry,
            executor: executor,
            maxIterations: maxIterations, limits: limits
        )
        return (loop, root)
    }

    // spec: SPEC-003-AC1
    @Test("single loop executes tool calls then returns a final answer")
    func executesToolsThenAnswers() async throws {
        let call = ToolCall(
            id: "call-1",
            name: "read",
            arguments: .object(["path": .string("sample.txt")])
        )
        let (loop, _) = try await makeHarness(provider: ScriptedProvider(calls: [[call]]))

        let transcript = try await loop.run(
            messages: [ChatMessage(role: .user, content: "Read sample.txt")],
            signal: AgentSignal()
        )

        #expect(transcript.count == 4)
        #expect(transcript[1].toolCalls == [call])
        #expect(transcript[2].toolResult?.content.contains("beta") == true)
        #expect(transcript[3].content == "Done.")
    }

    // spec: SPEC-003-AC2
    @Test("iteration cap throws when the model never stops calling tools")
    func iterationCapThrows() async throws {
        let call = ToolCall(id: "loop", name: "read", arguments: .object(["path": .string("sample.txt")]))
        let (loop, _) = try await makeHarness(provider: LoopingProvider(call: call), maxIterations: 2)

        do {
            _ = try await loop.run(
                messages: [ChatMessage(role: .user, content: "Loop forever")],
                signal: AgentSignal()
            )
            Issue.record("expected iteration cap failure")
        } catch let error as ToolError {
            #expect(error.errorDescription?.contains("Iteration cap") == true)
        } catch {
            Issue.record("unexpected error: \(error)")
        }
    }

    // spec: SPEC-003-AC3
    @Test("cancelled signal stops before calling the provider")
    func cancelledSignalStopsBeforeProvider() async throws {
        let call = ToolCall(id: "loop", name: "read", arguments: .object(["path": .string("sample.txt")]))
        let provider = LoopingProvider(call: call)
        let (loop, _) = try await makeHarness(provider: provider)
        let signal = AgentSignal()
        await signal.cancel()

        do {
            _ = try await loop.run(
                messages: [ChatMessage(role: .user, content: "Should not run")],
                signal: signal
            )
            Issue.record("expected cancellation")
        } catch let error as ToolError {
            #expect(error.errorDescription?.contains("cancelled") == true)
        }
        let streams = await provider.streamCount
        #expect(streams == 0)
    }

    // spec: SPEC-003-AC4
    @Test("iteration count is clamped to the hard maximum")
    func clampsIterationsToHardMaximum() async throws {
        let call = ToolCall(id: "loop", name: "read", arguments: .object(["path": .string("sample.txt")]))
        let provider = LoopingProvider(call: call)
        let (loop, _) = try await makeHarness(provider: provider, maxIterations: 10000, limits: RunLimits(repetitions: 30))

        do {
            _ = try await loop.run(
                messages: [ChatMessage(role: .user, content: "Loop")],
                signal: AgentSignal()
            )
            Issue.record("expected iteration cap failure")
        } catch is ToolError {
            // expected
        }
        let streams = await provider.streamCount
        #expect(streams == AgentLoop.hardMaxIterations)
    }
}

extension AgentLoopTests {
    // spec: SPEC-027-AC1
    @Test func stopRepeating() async throws {
        let call = ToolCall(id: "repeat", name: "read", arguments: .object(["path": .string("sample.txt")]))
        let provider = LoopingProvider(call: call)
        let (loop, _) = try await makeHarness(provider: provider)
        await #expect(throws: RunLimit.duplicate("read")) {
            try await loop.run(messages: [ChatMessage(role: .user, content: "read")], signal: AgentSignal())
        }
        #expect(await provider.streamCount == 3)
        #expect(RunLimit.duplicate("read").localizedDescription.contains("read"))
        #expect(RunLimit.empty.localizedDescription.contains("empty"))
        #expect(RunLimit.tokens.localizedDescription.contains("tokens"))
        #expect(RunLimit.tools.reason == "tools")
    }

    // spec: SPEC-027-AC3
    @Test func expires() async throws {
        let (loop, _) = try await makeHarness(provider: PassiveProvider(), limits: RunLimits(duration: .milliseconds(5)))
        await #expect(throws: RunLimit.deadline) {
            try await loop.run(messages: [], signal: AgentSignal()) { _ in
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }
}
