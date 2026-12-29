import Foundation

/// The only agent loop: one bounded iteration over streaming + tool execution.
/// No phases, graph runner, request classification, or stall-recovery heuristics.
actor AgentLoop {
    static let defaultMaxIterations = 12
    static let hardMaxIterations = 24

    private let provider: any ModelProvider
    private let registry: ToolRegistry
    private let executor: ToolExecutor
    private let diagnostics: Diagnostics?
    private let maxIterations: Int

    init(
        provider: any ModelProvider,
        registry: ToolRegistry,
        executor: ToolExecutor,
        diagnostics: Diagnostics? = nil,
        maxIterations: Int = AgentLoop.defaultMaxIterations
    ) {
        self.provider = provider
        self.registry = registry
        self.executor = executor
        self.diagnostics = diagnostics
        self.maxIterations = min(max(maxIterations, 1), Self.hardMaxIterations)
    }

    func run(
        messages: [ChatMessage],
        signal: AgentSignal,
        onUpdate: @MainActor @Sendable ([ChatMessage]) -> Void = { _ in }
    ) async throws -> [ChatMessage] {
        let started = Date()
        var iterations = 0
        var usage = TokenUsage(inputTokens: 0, outputTokens: 0)
        var transcript = messages

        do {
            for _ in 0 ..< maxIterations {
                if await signal.isCancelled || Task.isCancelled { throw ToolError.cancelled }
                iterations += 1

                let requestMessages = transcript
                let draft = ChatMessage(role: .assistant, content: "")
                let draftIndex = transcript.count
                transcript.append(draft)
                var state = DraftState(
                    draft: draft,
                    transcript: transcript,
                    draftIndex: draftIndex,
                    usage: usage,
                    streamFirstDelta: nil,
                    streamUsage: TokenUsage(inputTokens: 0, outputTokens: 0)
                )
                await onUpdate(transcript)

                let streamStarted = Date()
                for try await event in await provider.stream(
                    messages: requestMessages,
                    tools: registry.definitions,
                    signal: signal
                ) {
                    if await signal.isCancelled || Task.isCancelled { throw ToolError.cancelled }
                    await apply(event, state: &state, onUpdate: onUpdate)
                }
                if await signal.isCancelled || Task.isCancelled { throw ToolError.cancelled }
                usage = state.usage
                transcript = state.transcript
                await recordGeneration(
                    firstDelta: state.streamFirstDelta,
                    usage: state.streamUsage,
                    started: streamStarted
                )

                if state.draft.toolCalls.isEmpty {
                    await recordRun(outcome: "completed", iterations: iterations, usage: usage, started: started)
                    return transcript
                }

                for call in state.draft.toolCalls {
                    if await signal.isCancelled || Task.isCancelled { throw ToolError.cancelled }
                    await transcript.append(observation(for: call, signal: signal))
                    await onUpdate(transcript)
                }
            }

            throw ToolError.executionFailed("Iteration cap (\(maxIterations)) reached without a final answer.")
        } catch {
            let cancelled = Self.isCancellation(error)
            await recordRun(
                outcome: cancelled ? "cancelled" : "failed",
                iterations: iterations,
                usage: usage,
                started: started
            )
            throw error
        }
    }

    private func observation(for call: ToolCall, signal: AgentSignal) async -> ChatMessage {
        var result = await executor.execute(call, signal: signal)
        var message = ChatMessage(role: .tool)
        message.visual = result.visual
        result.visual = nil
        message.toolResult = result
        return message
    }

    static func isCancellation(_ error: Error) -> Bool {
        if let toolError = error as? ToolError, case .cancelled = toolError { return true }
        if let providerError = error as? ModelProviderError, providerError == .cancelled { return true }
        return error is CancellationError
    }

    private struct DraftState {
        var draft: ChatMessage
        var transcript: [ChatMessage]
        var draftIndex: Int
        var usage: TokenUsage
        var streamFirstDelta: Date?
        var streamUsage: TokenUsage
    }

    private func apply(
        _ event: ModelEvent,
        state: inout DraftState,
        onUpdate: @MainActor @Sendable ([ChatMessage]) -> Void
    ) async {
        switch event {
        case let .textDelta(delta):
            if state.streamFirstDelta == nil { state.streamFirstDelta = Date() }
            state.draft.content += delta
            state.transcript[state.draftIndex] = state.draft
            await onUpdate(state.transcript)
        case let .reasoningDelta(delta):
            if state.streamFirstDelta == nil { state.streamFirstDelta = Date() }
            state.draft.reasoning = (state.draft.reasoning ?? "") + delta
            state.transcript[state.draftIndex] = state.draft
            await onUpdate(state.transcript)
        case let .toolCalls(calls):
            state.draft.toolCalls.append(contentsOf: calls)
            state.transcript[state.draftIndex] = state.draft
            await onUpdate(state.transcript)
        case let .completed(totals):
            state.usage.inputTokens += totals.inputTokens
            state.usage.outputTokens += totals.outputTokens
            state.streamUsage = totals
        }
    }

    /// SPEC-032-AC1: run lifecycle counters only — never prompt or response text.
    private func recordRun(outcome: String, iterations: Int, usage: TokenUsage, started: Date) async {
        let durationMs = Int(Date().timeIntervalSince(started) * 1000)
        let message = "outcome=\(outcome) iterations=\(iterations)"
            + " tokens=\(usage.inputTokens)/\(usage.outputTokens) durationMs=\(durationMs)"
        await diagnostics?.record(Diagnostics.TraceEvent(kind: "run", message: message))
    }

    /// SPEC-032-AC3: per-stream timing and token counters, recorded at the loop
    /// so every provider — real or scripted — is covered by one seam.
    private func recordGeneration(firstDelta: Date?, usage: TokenUsage, started: Date) async {
        let durationMs = Int(Date().timeIntervalSince(started) * 1000)
        let ttftMs = firstDelta.map { Int($0.timeIntervalSince(started) * 1000) } ?? -1
        let message = "ttftMs=\(ttftMs) durationMs=\(durationMs) tokens=\(usage.inputTokens)/\(usage.outputTokens)"
        await diagnostics?.record(Diagnostics.TraceEvent(kind: "generation", message: message))
    }
}
