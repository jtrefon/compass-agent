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

enum ModelEvent: Sendable {
    case textDelta(String)
    case reasoningDelta(String)
    case toolCalls([ToolCall])
    case completed(TokenUsage)
}

enum ModelProviderError: Error, LocalizedError, Sendable {
    case notImplemented
    case cancelled

    var errorDescription: String? {
        switch self {
        case .notImplemented: "ModelProvider implementation is not yet available."
        case .cancelled: "Model generation cancelled."
        }
    }
}
