import Foundation

/// The only agent loop: one bounded iteration over streaming + tool execution.
/// No phases, graph runner, request classification, or stall-recovery heuristics.
actor AgentLoop {
    static let defaultMaxIterations = 12
    static let hardMaxIterations = 24

    private let provider: any ModelProvider
    private let registry: ToolRegistry
    private let executor: ToolExecutor
    private let maxIterations: Int

    init(
        provider: any ModelProvider,
        registry: ToolRegistry,
        executor: ToolExecutor,
        maxIterations: Int = AgentLoop.defaultMaxIterations
    ) {
        self.provider = provider
        self.registry = registry
        self.executor = executor
        self.maxIterations = min(max(maxIterations, 1), Self.hardMaxIterations)
    }

    func run(
        messages: [ChatMessage],
        signal: AgentSignal,
        onUpdate: @MainActor @Sendable ([ChatMessage]) -> Void = { _ in }
    ) async throws -> [ChatMessage] {
        var transcript = messages

        for _ in 0 ..< maxIterations {
            if await signal.isCancelled { throw ToolError.cancelled }

            let requestMessages = transcript
            var draft = ChatMessage(role: .assistant, content: "")
            let draftIndex = transcript.count
            transcript.append(draft)
            await onUpdate(transcript)

            let tools = await registry.definitions
            for try await event in await provider.stream(
                messages: requestMessages,
                tools: tools,
                signal: signal
            ) {
                if await signal.isCancelled { throw ToolError.cancelled }
                switch event {
                case let .textDelta(delta):
                    draft.content += delta
                    transcript[draftIndex] = draft
                    await onUpdate(transcript)
                case let .reasoningDelta(delta):
                    draft.reasoning = (draft.reasoning ?? "") + delta
                    transcript[draftIndex] = draft
                    await onUpdate(transcript)
                case let .toolCalls(calls):
                    draft.toolCalls.append(contentsOf: calls)
                    transcript[draftIndex] = draft
                    await onUpdate(transcript)
                case .completed:
                    break
                }
            }

            if draft.toolCalls.isEmpty { return transcript }

            for call in draft.toolCalls {
                if await signal.isCancelled { throw ToolError.cancelled }
                let result = await executor.execute(call, signal: signal)
                transcript.append(ChatMessage(role: .tool, content: "", toolResult: result))
                await onUpdate(transcript)
            }
        }

        throw ToolError.executionFailed("Iteration cap (\(maxIterations)) reached without a final answer.")
    }
}
