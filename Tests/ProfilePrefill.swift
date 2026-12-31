@testable import CompassAgent
import MLX
import MLXLMCommon
import MLXNN

enum ProfilePrefill: Error {
    case unsupportedLength, incompatibleModel

    static func validate(_ count: Int) throws {
        try Task.checkCancellation()
        guard (1 ... 512).contains(count) else { throw unsupportedLength }
    }

    static func projectionInput(_ hidden: MLXArray) -> MLXArray {
        // The pinned head verifies two positions. Only a long prompt takes this path.
        guard hidden.ndim == 3, hidden.dim(0) == 1, hidden.dim(1) > 128 else { return hidden }
        return hidden[0..., (-1)..., 0...]
    }
}

struct ProfileProcessor: UserInputProcessor {
    let base: any UserInputProcessor

    func prepare(input: UserInput) async throws -> LMInput {
        let prompt = try await base.prepare(input: input)
        try ProfilePrefill.validate(prompt.text.tokens.size)
        return prompt
    }
}

/// Only installed for a serialized speculative trial. The original tied embedding
/// stays intact and both modules reference the exact same quantized arrays.
private final class ProfileEmbedding: QuantizedEmbedding {
    let original: QuantizedEmbedding

    init(_ source: QuantizedEmbedding) {
        original = source
        super.init(
            weight: source.weight, scales: source.scales, biases: source.biases,
            groupSize: source.groupSize, bits: source.bits, mode: source.mode, globalScale: source.globalScale
        )
    }

    override func asLinear(_ input: MLXArray) -> MLXArray {
        let projection = ProfilePrefill.projectionInput(input)
        // Finish the prompt graph before the drafter allocates its private cache.
        if projection.dim(-2) != input.dim(-2) {
            eval(input)
            Memory.clearCache()
        }
        return super.asLinear(projection)
    }
}

extension ProfilePrefill {
    static func configure(_ model: ModelContainer, speculative: Bool) async throws {
        let key = "language_model.model.embed_tokens"
        await model.update { context in
            guard let embedding = context.model.namedModules().first(where: { $0.0 == key })?.1 as? QuantizedEmbedding
            else { return }
            let original = (embedding as? ProfileEmbedding)?.original ?? embedding
            let replacement = speculative ? ProfileEmbedding(original) : original
            context.model.update(modules: ModuleChildren.unflattened([(key, replacement)]))
        }
        let installed = await model.perform { context in
            context.model.namedModules().contains { name, module in
                name == key && module is QuantizedEmbedding && (module is ProfileEmbedding) == speculative
            }
        }
        guard installed else { throw incompatibleModel }
    }
}

struct ProfilePeak {
    enum Failure: Error { case unavailable }

    private var maximum: Int64 = 0

    mutating func record(bytes: Int64) throws {
        guard bytes > 0 else { throw Failure.unavailable }
        maximum = max(maximum, bytes)
    }

    func including(eventMB: Double) -> Double {
        max(eventMB, Double(maximum) / 1e6)
    }

    static func monitor() -> Task<ProfilePeak, Error> {
        Task {
            var peak = ProfilePeak()
            let probe = SystemMemoryProbe()
            repeat {
                try peak.record(bytes: probe.currentRSSBytes())
                do { try await Task.sleep(for: .milliseconds(5)) } catch is CancellationError { break }
            } while !Task.isCancelled
            return peak
        }
    }
}
