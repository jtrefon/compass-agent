@testable import CompassAgent
import Foundation
import MLX
import MLXGuidedGeneration
import MLXLMCommon
import Testing

@Suite("Schema-constrained Qwen calls")
struct GuidanceTests {
    private func matcher() throws -> GrammarConstraint {
        let tokens = (0 ... 127).compactMap { UnicodeScalar($0).map(String.init) }
        let tokenizer = try GrammarTokenizer(vocab: tokens, vocabType: .raw, eosTokenId: 0)
        let tool = ToolDefinition(name: "read", description: "Read", schema: ReadFileTool.schema, tier: .readOnly)
        return try ToolGrammar.compile(MLXMessageMapper.upstreamToolSpecs(from: [tool]), tokenizer: tokenizer)
    }

    // spec: SPEC-010-AC1
    @Test func validCall() throws {
        let grammar = try matcher()
        let sequence = "Inspecting.\n<tool_call>\n<function=read>\n<parameter=path>\nfile.txt\n</parameter>\n</function>\n</tool_call>"
        for byte in sequence.utf8 {
            _ = try grammar.commitToken(Int32(byte))
        }
        #expect(try grammar.commitToken(0).isTerminated)
    }

    // spec: SPEC-010-AC2
    @Test func undeclaredCall() throws {
        let grammar = try matcher()
        let processor = try ToolMask(grammar: grammar, eos: 0)
        var sample = processor.copy()
        sample.prompt(MLXArray([1]))
        for byte in "<tool_call>\n<function=".utf8 {
            sample.didSample(token: MLXArray(Int32(byte)))
        }
        let logits = sample.process(logits: MLXArray.zeros([1, 128]))
        #expect(logits[0, 120].item(Float.self) == -.infinity)
        #expect(logits[0, 114].item(Float.self) == 0)
        sample.didSample(token: MLXArray(Int32(120)))
        #expect(sample.process(logits: MLXArray.zeros([128]))[0].item(Float.self) == 0)
    }

    // spec: SPEC-010-AC4
    @Test func format() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let diagnostics = Diagnostics(directory: root)
        try await ToolGrammar.check(.qwen35, actual: .qwen35, diagnostics: diagnostics)
        let trace = try String(contentsOf: root.appendingPathComponent("trace.ndjson"), encoding: .utf8)
        #expect(trace.contains("qwen3_5"))
        await #expect(throws: ModelProviderError.self) {
            try await ToolGrammar.check(.qwen35, actual: .json, diagnostics: diagnostics)
        }
    }
}
