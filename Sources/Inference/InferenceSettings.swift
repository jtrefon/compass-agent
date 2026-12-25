import Foundation
import MLXLMCommon

/// Generation parameters derived from the model spec so caches are always bounded (SPEC-030-AC2).
struct InferenceSettings: Sendable, Equatable {
    let maxTokens: Int
    let maxKVSize: Int
    let prefillStepSize: Int
    let temperature: Float
    let topP: Float

    /// Hard cap on model-selected reasoning tokens so an answer is never starved (SPEC-030-AC2).
    static let reasoningBudgetTokens = 512
    /// Tokens reserved for the final answer after the reasoning budget closes.
    static let minimumAnswerTokens = 256

    static func `default`(for spec: ModelSpec) -> InferenceSettings {
        InferenceSettings(
            maxTokens: 4096,
            maxKVSize: spec.contextLength,
            prefillStepSize: 512,
            temperature: 0.3,
            topP: 0.95
        )
    }

    func generateParameters() -> GenerateParameters {
        GenerateParameters(
            maxTokens: maxTokens,
            maxKVSize: maxKVSize,
            temperature: temperature,
            topP: topP,
            prefill: PrefillParameters(stepSize: prefillStepSize)
        )
    }
}
