import Foundation
import MLXLMCommon

/// Request handed to the inference engine. The engine owns weights only; the provider owns lifecycle,
/// resource governance, and serialization.
struct MLXRequest: Sendable, Equatable {
    let messages: [ChatMessage]
    let tools: [ToolDefinition]
    let instructions: String?
}

/// Engine abstraction so provider behavior is tested weight-free with a scripted engine.
protocol MLXEngine: Actor {
    func load(vision: Bool) async throws
    func unload() async
    func stream(request: MLXRequest, signal: AgentSignal) -> AsyncThrowingStream<ModelEvent, Error>
}

/// Loaded model handle: owns the weights/session and streams upstream `Generation` values.
/// The live implementation wraps a `ModelContainer` and creates a `ChatSession` per request.
struct MLXGenerationRequest {
    let history: [Chat.Message]
    let last: Chat.Message
    let tools: [ToolSpec]?
    let parameters: GenerateParameters
}

protocol MLXLoadedModel: Actor {
    func stream(_ request: MLXGenerationRequest, signal: AgentSignal) async -> AsyncThrowingStream<Generation, Error>
}

/// Loads model weights from disk. The live implementation uses `LLMModelFactory` + `swift-transformers`.
protocol MLXModelLoading: Sendable {
    func loadModel(from directory: URL, vision: Bool) async throws -> any MLXLoadedModel
    func release() async
}

/// Injected generation inside the existing local adapter. Approval, masks, cancellation and event mapping stay shared.
protocol MLXSessionGenerating: Sendable {
    func events(
        _ request: sending MLXGenerationRequest, components: GenerationComponents
    ) async throws -> AsyncThrowingStream<Generation, Error>
    func completed(_ info: GenerateCompletionInfo)
}
