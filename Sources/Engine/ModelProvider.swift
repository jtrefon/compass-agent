import Foundation

/// The only inference interface the engine knows. Local MLX is the first implementation;
/// a remote provider can conform later without changing `AgentLoop`.
protocol ModelProvider: Actor, Sendable {
    func stream(
        messages: [ChatMessage],
        tools: [ToolDefinition],
        signal: AgentSignal
    ) -> AsyncThrowingStream<ModelEvent, Error>
}

enum ModelEvent: Sendable, Equatable {
    case textDelta(String)
    case reasoningDelta(String)
    case toolCalls([ToolCall])
    case completed(TokenUsage)
}

enum ModelProviderError: Error, LocalizedError, Equatable, Sendable {
    case modelNotInstalled(String)
    case cancelled
    case invalidToolCall(String)
    case generationFailed(String)

    var errorDescription: String? {
        switch self {
        case let .modelNotInstalled(path):
            "The local model is not installed at \(path). Download it before sending a message."
        case .cancelled:
            "Model generation cancelled."
        case let .invalidToolCall(detail):
            "The model produced an unsupported tool call: \(detail)"
        case let .generationFailed(message):
            "Model generation failed: \(message)"
        }
    }

    /// Single place mapping arbitrary errors (including cancellation) into provider errors.
    static func wrap(_ error: Error) -> ModelProviderError {
        if let providerError = error as? ModelProviderError { return providerError }
        if error is CancellationError { return .cancelled }
        return .generationFailed(error.localizedDescription)
    }
}

/// Builds a model event stream whose producer task is cancelled when the consumer stops iterating.
func makeModelEventStream(
    _ produce: @escaping @Sendable (AsyncThrowingStream<ModelEvent, Error>.Continuation) async -> Void
) -> AsyncThrowingStream<ModelEvent, Error> {
    let (stream, continuation) = AsyncThrowingStream<ModelEvent, Error>.makeStream()
    let task = Task { await produce(continuation) }
    continuation.onTermination = { _ in task.cancel() }
    return stream
}
