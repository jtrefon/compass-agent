import Foundation
import MLXLMCommon

/// Pure mapping from upstream `Generation` events to a domain-facing event kind.
enum MLXGenerationKind: Sendable, Equatable {
    case text(String)
    case reasoning(String)
    case toolCall(ToolCall)
    case rejected(String)
    case completed(TokenUsage)
    case ignored
}

enum MLXGenerationMapper {
    static func map(_ generation: Generation) -> MLXGenerationKind {
        switch generation {
        case let .chunk(text):
            .text(text)
        case let .reasoning(text):
            .reasoning(text)
        case let .toolCall(call):
            .toolCall(MLXMessageMapper.toolCall(from: call))
        case let .rejectedToolCall(rejected):
            .rejected(rejected.reason.rawValue)
        case let .info(info):
            .completed(TokenUsage(
                inputTokens: info.promptTokenCount + info.cachedPromptTokenCount,
                outputTokens: info.generationTokenCount
            ))
        case .steering:
            .ignored
        }
    }
}
