@testable import CompassAgent
import Foundation
import MLX
import MLXGuidedGeneration
@_spi(Testing) import MLXLLM
import MLXLMCommon
import MLXScriptedLM
import Testing

/// Share the serialized runtime suite. The live loader tests mutate process-wide MLX allocator limits.
extension MLXLiveRuntimeTests {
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
            try #require(!sample.failed, "failed on byte \(byte)")
        }
        let logits = sample.process(logits: MLXArray.zeros([1, 128])).asArray(Float.self)
        #expect(logits[120] == -.infinity)
        #expect(logits[114] == 0)
        sample.didSample(token: MLXArray(Int32(120)))
        #expect(sample.process(logits: MLXArray.zeros([128])).asArray(Float.self).first == 0)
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

extension MLXLiveRuntimeTests {
    // spec: SPEC-010-AC1
    @Test func terminalLookahead() throws {
        var mask = try ToolMask(grammar: matcher(), eos: 0)
        mask.didSample(token: MLXArray(Int32(0)))
        _ = mask.process(logits: MLXArray.zeros([128]))
        mask.didSample(token: MLXArray(Int32(0)))
        #expect(!mask.failed)
    }

    // spec: SPEC-010-AC4
    @Test func scriptedGuidance() async throws {
        try await Device.withDefaultDevice(.cpu) {
            var configuration = ModelConfiguration(id: "fixture")
            configuration.toolCallFormat = .qwen35
            let scenario = try ScriptedScenario(
                transcript: Transcript([.user("hello"), .assistant("hi")]), configuration: configuration
            ) { size in
                Gemma3TextModel(.smallConfiguration(vocabularySize: size))
            }
            let model = LiveMLXLoadedModel(container: ModelContainer(context: scenario.context), format: .qwen35, diagnostics: nil)
            let tool = ToolDefinition(name: "list", description: "List", schema: ListFilesTool.schema, tier: .readOnly)
            let specs = MLXMessageMapper.upstreamToolSpecs(from: [tool])
            for tools in [nil, specs, specs] {
                let request = MLXGenerationRequest(history: [], last: .user("hello"), tools: tools, parameters: .init(maxTokens: 10))
                let stream = await model.stream(request, signal: AgentSignal())
                var answer = ""
                for try await event in stream {
                    if case let .chunk(text) = event { answer += text }
                }
                #expect(answer == "hi")
            }
        }
    }
}

@MainActor
extension MLXLiveRuntimeTests {
    // spec: SPEC-043-AC1
    @Test func noArgumentScreenshot() async throws {
        let root = FileManager.default.temporaryDirectory
        let app = AppContainer(workspaceRoot: root, provider: PassiveProvider())
        let tools = await app.registry.definitions
        let specs = MLXMessageMapper.upstreamToolSpecs(from: tools)
        let tokens = (0 ... 127).compactMap { UnicodeScalar($0).map(String.init) }
        let vocabulary = try GrammarTokenizer(vocab: tokens, vocabType: .raw, eosTokenId: 0)
        let grammar = try ToolGrammar.compile(specs, tokenizer: vocabulary)
        let call = "<tool_call>\n<function=take_screenshot>\n</function>\n</tool_call>"
        for byte in call.utf8 {
            _ = try grammar.commitToken(Int32(byte))
        }
        #expect(try grammar.commitToken(0).isTerminated)
    }
}

private struct RejectedTrial: MLXSessionGenerating {
    func events(
        _ request: sending MLXGenerationRequest, components: GenerationComponents
    ) async throws -> AsyncThrowingStream<Generation, Error> {
        throw ProfilePrefill.invalidContinuation
    }

    func completed(_ info: GenerateCompletionInfo) {
        Issue.record("A rejected trial reported completion")
    }
}

extension MLXLiveRuntimeTests {
    // spec: SPEC-040-AC8
    @Test func rejectedSessionCannotFallBack() async throws {
        try await Device.withDefaultDevice(.cpu) {
            let fixture = try ScriptedScenario(
                transcript: Transcript([.user("test"), .assistant("fallback")]), configuration: ModelConfiguration(id: "test")
            ) { size in Gemma3TextModel(.smallConfiguration(vocabularySize: size)) }
            let model = LiveMLXLoadedModel(
                container: ModelContainer(context: fixture.context), format: .qwen35, diagnostics: nil, session: RejectedTrial()
            )
            let request = MLXGenerationRequest(history: [], last: .user("test"), tools: nil, parameters: .init(maxTokens: 10))
            let events = await model.stream(request, signal: AgentSignal())
            await #expect(throws: ProfilePrefill.invalidContinuation) {
                for try await _ in events { Issue.record("A failed trial emitted output") }
            }
        }
    }
}
