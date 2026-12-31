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
    private let limits: RunLimits
    private let rules: ProjectRules?

    init(
        provider: any ModelProvider,
        registry: ToolRegistry,
        executor: ToolExecutor,
        diagnostics: Diagnostics? = nil,
        maxIterations: Int = AgentLoop.defaultMaxIterations, limits: RunLimits = RunLimits(), rules: ProjectRules? = nil
    ) {
        self.limits = limits
        self.rules = rules
        self.provider = provider
        self.registry = registry
        self.executor = executor
        self.diagnostics = diagnostics
        self.maxIterations = min(max(maxIterations, 1), Self.hardMaxIterations)
    }

    func run(
        messages: [ChatMessage],
        signal: AgentSignal,
        onUpdate: @escaping @MainActor @Sendable ([ChatMessage]) async -> Void = { _ in }
    ) async throws -> [ChatMessage] {
        try await withThrowingTaskGroup(of: [ChatMessage].self) { group in
            group.addTask { try await self.perform(messages: messages, signal: signal, onUpdate: onUpdate) }
            group.addTask { [limits] in
                try await Task.sleep(for: limits.duration)
                throw RunLimit.deadline
            }
            defer { group.cancelAll() }
            guard let result = try await group.next() else { throw CancellationError() }
            return result
        }
    }

    private func perform(
        messages: [ChatMessage],
        signal: AgentSignal,
        onUpdate: @MainActor @Sendable ([ChatMessage]) async -> Void
    ) async throws -> [ChatMessage] {
        let started = Date()
        let deadline = ContinuousClock.now.advanced(by: limits.duration)
        var meter = RunMeter(limits: limits)
        var context = messages.reversed().compactMap(\.context).first ?? TurnContext(rules: [])
        var iterations = 0
        var usage = TokenUsage(inputTokens: 0, outputTokens: 0)
        var transcript = messages

        do {
            context.rules = try rules?.read() ?? []
            for _ in 0 ..< maxIterations {
                if await signal.isCancelled || Task.isCancelled { throw ToolError.cancelled }
                iterations += 1

                let requestMessages = try context.request(transcript, meter: &meter)
                let state = try await generate(
                    input: GenerationInput(messages: transcript, requestMessages: requestMessages, context: context, usage: usage),
                    signal: signal,
                    meter: &meter,
                    onUpdate: onUpdate
                )
                transcript = state.transcript
                usage = state.usage
                try meter.finish(state.draft)
                if state.draft.toolCalls.isEmpty {
                    await recordRun(meter, stop: "completed", iterations: iterations, usage: usage, started: started)
                    return transcript
                }

                for call in state.draft.toolCalls {
                    if await signal.isCancelled || Task.isCancelled { throw ToolError.cancelled }
                    try meter.begin(call)
                    let result = await executor.execute(call, signal: signal)
                    context.observe(result.matches + [result.fact].compactMap(\.self))
                    if result.cached { meter.cached += 1 }
                    try meter.consume(result.content)
                    var item = observation(result)
                    item.context = context
                    transcript.append(item)
                    await onUpdate(transcript)
                }
            }

            throw ToolError.executionFailed("Iteration cap (\(maxIterations)) reached without a final answer.")
        } catch {
            let stop = ContinuousClock.now >= deadline ? "deadline" : Self.stopReason(error)
            await recordRun(meter, stop: stop, iterations: iterations, usage: usage, started: started)
            throw error
        }
    }

    private struct GenerationInput {
        let messages: [ChatMessage]
        let requestMessages: [ChatMessage]
        let context: TurnContext
        let usage: TokenUsage
    }

    private func generate(
        input: GenerationInput,
        signal: AgentSignal,
        meter: inout RunMeter,
        onUpdate: @MainActor @Sendable ([ChatMessage]) async -> Void
    ) async throws -> DraftState {
        var transcript = input.messages
        var draft = ChatMessage(role: .assistant, content: "")
        draft.context = input.context
        let draftIndex = transcript.count
        transcript.append(draft)
        var state = DraftState(
            draft: draft,
            transcript: transcript,
            draftIndex: draftIndex,
            usage: input.usage,
            streamFirstDelta: nil,
            streamUsage: TokenUsage(inputTokens: 0, outputTokens: 0)
        )
        await onUpdate(transcript)

        let streamStarted = Date()
        for try await event in await provider.stream(
            messages: input.requestMessages,
            tools: registry.definitions,
            signal: signal
        ) {
            if await signal.isCancelled || Task.isCancelled { throw ToolError.cancelled }
            switch event {
            case let .textDelta(text), let .reasoningDelta(text): try meter.charge(tokens: max(1, text.utf8.count / 3))
            default: break
            }
            await apply(event, state: &state, onUpdate: onUpdate)
        }
        if await signal.isCancelled || Task.isCancelled { throw ToolError.cancelled }
        await recordGeneration(
            firstDelta: state.streamFirstDelta,
            usage: state.streamUsage,
            started: streamStarted
        )

        return state
    }

    private func observation(_ payload: ToolResult) -> ChatMessage {
        var result = payload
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
        onUpdate: @MainActor @Sendable ([ChatMessage]) async -> Void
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
            if !calls.isEmpty, state.streamFirstDelta == nil { state.streamFirstDelta = Date() }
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
    private static func stopReason(_ error: Error) -> String {
        if let limit = error as? RunLimit { return limit.reason }
        if case ToolError.executionFailed = error { return "iterations" }
        return isCancellation(error) ? "cancelled" : "error"
    }

    private func recordRun(_ meter: RunMeter, stop: String, iterations: Int, usage: TokenUsage, started: Date) async {
        let duration = Int(Date().timeIntervalSince(started) * 1000)
        let report = meter.snapshot(stop: stop, iterations: iterations, duration: duration, usage: usage)
        var event = Diagnostics.TraceEvent(kind: "run", message: report.summary)
        event.run = report
        await diagnostics?.record(event)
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
