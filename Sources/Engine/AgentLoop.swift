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

        for _ in 0..<maxIterations {
            if await signal.isCancelled { throw ToolError.cancelled }

            var text = ""
            var toolCalls: [ToolCall] = []
            var usage = TokenUsage()

            for try await event in await provider.stream(
                messages: transcript,
                tools: await registry.definitions,
                signal: signal
            ) {
                if await signal.isCancelled { throw ToolError.cancelled }
                switch event {
                case .textDelta(let delta): text += delta
                case .reasoningDelta: break
                case .toolCalls(let calls): toolCalls.append(contentsOf: calls)
                case .completed(let tokenUsage): usage = tokenUsage
                }
            }

            let assistant = ChatMessage(role: .assistant, content: text, toolCalls: toolCalls)
            transcript.append(assistant)
            await onUpdate(transcript)

            if toolCalls.isEmpty { return transcript }

            for call in toolCalls {
                if await signal.isCancelled { throw ToolError.cancelled }
                let result = await executor.execute(call, signal: signal)
                transcript.append(ChatMessage(role: .tool, content: "", toolResult: result))
                await onUpdate(transcript)
            }
            _ = usage
        }

        throw ToolError.executionFailed("Iteration cap (\(maxIterations)) reached without a final answer.")
    }
}
