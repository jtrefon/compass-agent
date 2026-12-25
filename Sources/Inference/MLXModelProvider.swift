import Foundation
import MLXLMCommon

/// Local in-process MLX implementation of `ModelProvider`.
///
/// Bootstrap stub: Phase 1 implements this with `MLXLMCommon.ChatSession`:
///   - load `ModelConfiguration(id: ModelCatalog.default.id)` via `LLMModelFactory.shared.loadContainer`
///   - `ChatSession.streamDetails(to: [Chat.Message])` yields `Generation.chunk`,
///     `.reasoning`, and `.toolCall` — map those to `ModelEvent` directly.
///   - use `MLXGuidedGeneration` / `ToolCallFormat` for constrained tool-call decoding.
///   - unload on `DispatchSource.makeMemoryPressureSource(.warning)`; never on user Stop.
actor MLXModelProvider: ModelProvider {
    private let modelID: String

    init(modelID: String = ModelCatalog.default.id) {
        self.modelID = modelID
    }

    func stream(
        messages: [ChatMessage],
        tools: [ToolDefinition],
        signal: AgentSignal
    ) -> AsyncThrowingStream<ModelEvent, Error> {
        AsyncThrowingStream { continuation in
            Task {
                if await signal.isCancelled {
                    continuation.finish(throwing: ModelProviderError.cancelled)
                } else {
                    continuation.finish(throwing: ModelProviderError.notImplemented)
                }
            }
        }
    }
}
