@testable import CompassAgent
import MLX
import MLXLMCommon
import MLXNN

enum ProfilePrefill: Error {
    case unsupportedLength, incompatibleModel, invalidContinuation

    static func chunks(_ tokens: [Int]) throws -> [[Int]] {
        guard !tokens.isEmpty else { throw unsupportedLength }
        guard tokens.count > 512 else { return [tokens] }
        let count = (tokens.count - 1) / 448 + 1
        let (width, remainder) = tokens.count.quotientAndRemainder(dividingBy: count)
        return (0 ..< count).map { index in
            let start = index * width + min(index, remainder)
            let end = start + width + (index < remainder ? 1 : 0)
            return Array(tokens[start ..< end])
        }
    }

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
        if let tokens = input.additionalContext?["profileChunk"] as? [Int] {
            try ProfilePrefill.validate(tokens.count)
            return LMInput(tokens: MLXArray(tokens))
        }
        let prompt = try await base.prepare(input: input)
        try ProfilePrefill.validate(prompt.text.tokens.size)
        return prompt
    }
}

/// Only installed for a serialized speculative trial. The original tied embedding
/// stays intact and both modules reference the exact same quantized arrays.
private final class ProfileEmbedding: QuantizedEmbedding {
    var continuation: ChatSession?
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
        if input.ndim == 3, projection.dim(1) != input.dim(1) {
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
            let modules = context.model.namedModules()
            guard let embedding = modules.first(where: { $0.0 == key })?.1 as? QuantizedEmbedding
            else { return }
            let original = (embedding as? ProfileEmbedding)?.original ?? embedding
            let replacement = speculative ? ProfileEmbedding(original) : original
            var updates: [(String, Module)] = [(key, replacement)]
            for (name, module) in modules where name.hasSuffix(".mlp.down_proj") {
                guard let linear = module as? QuantizedLinear else { return }
                let base = (linear as? ProfileDownProjection)?.original ?? linear
                updates.append((name, speculative ? ProfileDownProjection(base) : base))
            }
            guard updates.count > 1 else { return }
            _ = try? context.model.update(modules: ModuleChildren.unflattened(updates), verify: .noUnusedKeys)
        }
        let installed = await model.perform { context in
            let modules = context.model.namedModules()
            let projections = modules.filter { $0.0.hasSuffix(".mlp.down_proj") }
            guard !projections.isEmpty, projections.allSatisfy({ ($0.1 is ProfileDownProjection) == speculative }) else { return false }
            return modules.contains { name, module in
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

final class ProfileDownProjection: QuantizedLinear {
    weak var history: MambaCache?
    let original: QuantizedLinear

    init(_ source: QuantizedLinear) {
        original = source
        super.init(
            weight: source.weight, bias: source.bias, scales: source.scales, biases: source.biases,
            groupSize: source.groupSize, bits: source.bits, mode: source.mode, globalScale: source.globalScale
        )
    }

    override func callAsFunction(_ input: MLXArray) -> MLXArray {
        let output = super.callAsFunction(input)
        // Release intermediates layer by layer instead of queuing the entire prefill graph.
        if input.ndim == 3, input.dim(1) > 2 {
            ProfilePrefill.finish(output, history: history)
        }
        return output
    }
}

extension ProfilePrefill {
    static func finish(_ output: MLXArray, history: MambaCache?) {
        guard let cache = history, let tail = cache[0], tail.ndim == 3, tail.dim(1) > 0 else {
            eval(output)
            return
        }
        // A contiguous slice can still own the full convolution input. Gather the
        // live rows into fresh storage without converting their dtype.
        let copy = tail.take(MLXArray(0 ..< tail.dim(1)), axis: 1)
        eval(output, copy)
        cache[0] = copy
    }
}

struct MTPProof {
    private(set) var proposed = 0
    private(set) var accepted = 0
    private(set) var invalid = false

    mutating func record(proposals: Int?, accepted: Int?, fallback: Bool) {
        guard !fallback, let proposals, let accepted, proposals > 0, (0 ... proposals).contains(accepted) else {
            invalid = true
            return
        }
        proposed += proposals
        self.accepted += accepted
    }

    var complete: Bool { !invalid && accepted > 0 && accepted < proposed }
}

struct ProfileSession: Sendable {
    let model: ModelContainer
    let parameters: GenerateParameters
    let draft: SpeculativeDecodingConfig

    private func makeSession(target: any LanguageModel) throws -> ChatSession {
        let cache = try target.newCache(parameters: parameters)
        var bound = 0
        for (name, module) in target.namedModules() {
            guard let projection = module as? ProfileDownProjection else { continue }
            let parts = name.split(separator: ".")
            guard let layer = parts.firstIndex(of: "layers"), layer + 1 < parts.count,
                  let index = Int(parts[layer + 1]), cache.indices.contains(index)
            else { throw ProfilePrefill.incompatibleModel }
            if let recurrent = cache[index] as? MambaCache {
                projection.history = recurrent
                bound += 1
            }
        }
        guard bound > 0, bound == cache.filter({ $0 is MambaCache }).count else { throw ProfilePrefill.incompatibleModel }
        return ChatSession(model, cache: cache, speculativeDecoding: draft, generateParameters: parameters)
    }

    func stream(
        _ messages: consuming [Chat.Message],
        components: GenerationComponents,
        tools: [ToolSpec]?
    ) async throws -> AsyncThrowingStream<Generation, Error> {
        try await model.perform(nonSendable: messages) { context, input in
            let session = try makeSession(target: context.model)
            session.components = components
            session.tools = tools
            return session.streamDetails(to: input)
        }
    }
}

extension ProfileSession {
    /// Render once, then advance both caches without emitting or appending a sampled token.
    func live(
        _ request: sending MLXGenerationRequest,
        components: GenerationComponents
    ) async throws -> AsyncThrowingStream<Generation, Error> {
        let tools = request.tools
        let messages = request.history + [request.last]
        let tokens = try await model.perform(nonSendable: messages) { context, chat in
            guard let processor = context.processor as? ProfileProcessor else { throw ProfilePrefill.incompatibleModel }
            let prompt = try await processor.base.prepare(input: UserInput(chat: chat, tools: tools))
            guard prompt.text.mask == nil, prompt.image == nil, prompt.video == nil, prompt.audio == nil else {
                throw ProfilePrefill.incompatibleModel
            }
            return prompt.text.tokens.asArray(Int.self)
        }
        let chunks = try ProfilePrefill.chunks(tokens)
        var elapsed = 0.0
        do {
            for (index, chunk) in chunks.enumerated() {
                try Task.checkCancellation()
                let last = index == chunks.count - 1
                let stream = try await part(chunk, first: index == 0, last: last, components: components, tools: request.tools)
                if last {
                    return accounted(stream, prefix: tokens.count - chunk.count, seconds: elapsed, finalCount: chunk.count)
                }
                var seen = false
                for try await event in stream {
                    guard case let .info(info) = event, !seen, info.generationTokenCount == 0, info.promptTokenCount == chunk.count,
                          info.passthroughReason == nil, info.speculativeDecodingFallbackReason == nil, info.evictedTokenCount == 0
                    else { throw ProfilePrefill.invalidContinuation }
                    seen = true
                    elapsed += info.promptTime
                }
                guard seen else { throw ProfilePrefill.invalidContinuation }
            }
            throw ProfilePrefill.unsupportedLength
        } catch {
            await model.update { context in
                for case let embedding as ProfileEmbedding in context.model.modules() { embedding.continuation = nil }
            }
            throw error
        }
    }

    private func part(
        _ tokens: [Int], first: Bool, last: Bool, components: GenerationComponents, tools: [ToolSpec]?
    ) async throws -> AsyncThrowingStream<Generation, Error> {
        try await model.perform { context in
            guard let embedding = context.model.modules().compactMap({ $0 as? ProfileEmbedding }).first,
                  first == (embedding.continuation == nil)
            else { throw ProfilePrefill.invalidContinuation }
            let session = try embedding.continuation ?? makeSession(target: context.model)
            embedding.continuation = last ? nil : session
            session.additionalContext = ["profileChunk": tokens]
            session.components = last ? components : GenerationComponents()
            session.tools = tools
            session.generateParameters.maxTokens = last ? parameters.maxTokens : 0
            return session.streamDetails(to: [Chat.Message.user("")])
        }
    }

    private func accounted(
        _ stream: AsyncThrowingStream<Generation, Error>, prefix: Int, seconds: Double, finalCount: Int
    ) -> AsyncThrowingStream<Generation, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    for try await event in stream {
                        try Task.checkCancellation()
                        guard case let .info(info) = event else {
                            continuation.yield(event)
                            continue
                        }
                        guard info.promptTokenCount == finalCount, info.evictedTokenCount == 0 else {
                            throw ProfilePrefill.invalidContinuation
                        }
                        continuation.yield(.info(info.including(prefix: prefix, seconds: seconds)))
                    }
                    continuation.finish()
                } catch { continuation.finish(throwing: error) }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }
}

private extension GenerateCompletionInfo {
    func including(prefix: Int, seconds: Double) -> GenerateCompletionInfo {
        GenerateCompletionInfo(
            promptTokenCount: promptTokenCount + prefix, cachedPromptTokenCount: cachedPromptTokenCount,
            generationTokenCount: generationTokenCount, evictedTokenCount: evictedTokenCount,
            reasoningTokenCount: reasoningTokenCount, answerTokenCount: answerTokenCount,
            promptTime: promptTime + seconds, generationTime: generateTime, stopReason: stopReason,
            proposedDraftTokens: proposedDraftTokens, acceptedDraftTokens: acceptedDraftTokens,
            passthroughReason: passthroughReason, speculativeDecodingTelemetry: speculativeDecodingTelemetry,
            rejectedToolCallCount: rejectedToolCallCount, recoveredToolCallCount: recoveredToolCallCount,
            speculativeDecodingFallbackReason: speculativeDecodingFallbackReason
        )
    }
}
