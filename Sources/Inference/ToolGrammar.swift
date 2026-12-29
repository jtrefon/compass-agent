import Foundation
import MLX
import MLXGuidedGeneration
import MLXLMCommon
import Synchronization

/// One compiled schema per loaded model. Every stream receives a fresh matcher.
struct ToolGrammar {
    private var cached: (key: Data, grammar: GrammarConstraint)?

    static func check(_ format: ModelToolFormat, actual: ToolCallFormat?, diagnostics: Diagnostics?) async throws {
        guard format == .qwen35, actual == .qwen35 else {
            throw ModelProviderError.invalidToolCall("This model does not support guided Qwen 3.5 tools.")
        }
        await diagnostics?.record(.init(kind: "guidance", message: "format=qwen3_5 guided=true"))
    }

    /// The vocabulary belongs to the loaded tokenizer, independent of the selected tools.
    /// Build it once off the generation actor while the model starts its first turn.
    static func prepare(_ tokenizer: any Tokenizer) -> Task<GrammarTokenizer, Error> {
        Task(priority: .utility) {
            guard let eos = tokenizer.eosTokenId else { throw ModelProviderError.invalidToolCall("Missing stop token.") }
            let vocab = TokenizerVocabExtractor.extractForGrammar(from: tokenizer)
            try Task.checkCancellation()
            guard vocab.vocab.indices.contains(eos) else { throw ModelProviderError.invalidToolCall("Incomplete vocabulary.") }
            return try GrammarTokenizer(vocab: vocab.vocab, vocabType: vocab.vocabType, eosTokenId: Int32(eos))
        }
    }

    mutating func processor(_ tools: [ToolSpec], vocabulary: GrammarTokenizer, eos: Int) throws -> ToolMask {
        let key = try JSONSerialization.data(withJSONObject: tools, options: .sortedKeys)
        if let cached, cached.key == key { return try ToolMask(grammar: cached.grammar, eos: eos) }
        let grammar = try Self.compile(tools, tokenizer: vocabulary)
        cached = (key, grammar)
        return try ToolMask(grammar: grammar, eos: eos)
    }

    static func compile(_ tools: [ToolSpec], tokenizer: GrammarTokenizer) throws -> GrammarConstraint {
        let tags: [[String: Any]] = try tools.map { tool in
            guard let function = tool["function"] as? ToolSpec, let name = function["name"] as? String,
                  let schema = function["parameters"] as? ToolSpec
            else {
                throw ModelProviderError.invalidToolCall("Missing tool schema.")
            }
            // The Qwen parameter compiler requires a property. A closed empty
            // object permits only the newline separating the function tags.
            let closed = schema["additionalProperties"] as? Bool == false
            if closed, let properties = schema["properties"] as? ToolSpec, properties.isEmpty {
                return ["type": "tag", "begin": "<tool_call>\n<function=\(name)>",
                        "content": ["type": "const_string", "value": "\n"],
                        "end": "</function>\n</tool_call>"]
            }
            return ["type": "tag", "begin": "<tool_call>\n<function=\(name)>\n",
                    "content": ["type": "qwen_xml_parameter", "json_schema": schema],
                    "end": "\n</function>\n</tool_call>"]
        }
        let format: [String: Any] = ["type": "triggered_tags", "triggers": ["<tool_call>"], "tags": tags]
        let source = try JSONSerialization.data(withJSONObject: ["type": "structural_tag", "format": format])
        return try GrammarConstraint(tokenizer: tokenizer, structuralTag: String(data: source, encoding: .utf8) ?? "")
    }
}

/// XGrammar masks sampled tokens. MLXLMCommon alone produces structured calls.
struct ToolMask: LogitProcessor, Sendable {
    private var matcher: GrammarConstraint
    private let eos: Int
    private var terminated = false
    private var tokens: [Int32] = []
    private final class Failure: Sendable { let value = Mutex(false) }
    private let failure = Failure()

    init(grammar: GrammarConstraint, eos: Int) throws {
        matcher = try grammar.freshMatcher()
        self.eos = eos
    }

    var failed: Bool { failure.value.withLock { $0 } }

    func copy() -> Self {
        var result = self
        // The pinned XGrammar bridge cannot fork. Recreate an independent matcher at the same position.
        do {
            result.matcher = try matcher.freshMatcher()
            for id in tokens { _ = try result.matcher.commitToken(id) }
        } catch { failure.value.withLock { $0 = true } }
        return result
    }

    func prompt(_ prompt: MLXArray) {}

    func process(logits: MLXArray) -> MLXArray {
        let count = logits.dim(-1)
        if terminated { return logits }
        // Let Metal evaluate the forward pass while XGrammar computes the next mask.
        asyncEval(logits)
        if !failed, let mask = try? matcher.computeMask(), !mask.isTerminated {
            guard mask.needsApply else { return logits }
            let packed = MLXArray(mask.mask).reshaped([-1, 1])
            let bits = bitwiseAnd(rightShift(packed, MLXArray(0 ..< 32)), 1).reshaped([-1])
            let valid = bits.size < count ? concatenated([bits, MLXArray.zeros([count - bits.size], type: Int32.self)]) : bits
            return MLX.where(valid[0 ..< count] .== 1, logits, -Float.infinity)
        }
        failure.value.withLock { $0 = true }
        return MLX.where(MLXArray(0 ..< count) .== eos, Float(0), -Float.infinity)
    }

    mutating func didSample(token: MLXArray) {
        guard !terminated else { return }
        let id = token.item(Int32.self)
        tokens.append(id)
        do { terminated = try matcher.commitToken(id).isTerminated } catch { failure.value.withLock { $0 = true } }
    }
}
