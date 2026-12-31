@testable import CompassAgent
import Foundation
import MLX
@preconcurrency import MLXLLM
import MLXLMCommon
import MLXNN
import Testing

private struct TargetTokenizer: TokenizerLoader {
    let tokenizer: any MLXLMCommon.Tokenizer

    func load(from directory: URL) async throws -> any MLXLMCommon.Tokenizer {
        tokenizer
    }
}

private struct Observation: Codable {
    var workload: String
    var mode: String
    var firstReasoning: Double?
    var firstAnswer: Double?
    var prefill = 0.0
    var elapsed = 0.0
    var peakMB = 0.0
    var first = 0.0
    var tokens = 0
    var decode = 0.0
    var proposed = 0
    var verified = 0
    var fallback = false
    var cached = 0
    var outcome = TrialOutcome(correct: false, truncated: false, toolValid: true, reasoning: 0)
    var accepted = false

    mutating func record(_ info: GenerateCompletionInfo, turn: Int) {
        prefill += info.promptTime
        if turn == 0 { cached = info.cachedPromptTokenCount }
        outcome.reasoning += info.reasoningTokenCount ?? 0
        if case .length = info.stopReason { outcome.truncated = true }
        tokens += info.generationTokenCount
        decode += info.generateTime
        proposed += info.proposedDraftTokens ?? 0
        verified += info.acceptedDraftTokens ?? 0
        if info.speculativeDecodingFallbackReason != nil || info.passthroughReason != nil ||
            (mode == "mtp" && info.proposedDraftTokens == nil) { fallback = true }
    }
}

private struct RunProfile: Codable {
    let revision: String
    let initialLoad: Double
    let warmReload: Double
    var samples: [Observation] = []
    var distribution: [String: ProfileSummary] = [:]

    mutating func summarize() {
        let groups = Dictionary(grouping: samples) { $0.workload + "." + $0.mode }
        for (key, rows) in groups {
            distribution[key + ".prefill"] = ProfileSummary(rows.map(\.prefill))
            distribution[key + ".reasoning"] = ProfileSummary(rows.compactMap(\.firstReasoning))
            distribution[key + ".answer"] = ProfileSummary(rows.compactMap(\.firstAnswer))
            distribution[key + ".correct"] = ProfileSummary(rows.filter(\.outcome.correct).map(\.elapsed))
        }
    }
}

private struct RequestFixture {
    let workload: String
    let prompt: String
    let expected: String
    var tools: [ToolSpec]?
    var constraint: ToolMask?
}

@Suite(.serialized)
struct ResponseProfileTests {
    private static let build = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        .deletingLastPathComponent().appendingPathComponent(".build")
    private let store = ModelStore()
    private let governor = ResourceGovernor(probe: SystemMemoryProbe())

    // spec: SPEC-040-AC4
    @Test
    func boundedPrefill() throws {
        try Device.withDefaultDevice(.cpu) {
            for count in [1, 2, 128, 129, 511, 512] {
                try ProfilePrefill.validate(count)
                let hidden = MLXArray(Array(0 ..< count)).reshaped(1, count, 1)
                let projected = ProfilePrefill.projectionInput(hidden)
                let expected = count > 128 ? [count - 1] : Array(0 ..< count)
                #expect(projected.asArray(Int.self) == expected)
                #expect(hidden.dim(1) == count)
            }
            #expect(throws: ProfilePrefill.self) { try ProfilePrefill.validate(0) }
            #expect(throws: ProfilePrefill.self) { try ProfilePrefill.validate(513) }
        }
    }

    // spec: SPEC-040-AC5
    @Test
    func peakBetweenEvents() throws {
        var peak = ProfilePeak()
        try peak.record(bytes: 3_100_000_000)
        try peak.record(bytes: 2_800_000_000)
        #expect(peak.including(eventMB: 2900) == 3100)
        #expect(peak.including(eventMB: 3200) == 3200)
        #expect(throws: ProfilePeak.Failure.self) { try peak.record(bytes: 0) }
    }

    // spec: SPEC-040-AC6
    @Test
    func layerProjection() {
        Device.withDefaultDevice(.cpu) {
            let source = QuantizedLinear(weight: MLXArray(0 ..< 4096).asType(.float32).reshaped(64, 64), bias: nil)
            let bounded = ProfileDownProjection(source)
            #expect(bounded.weight === source.weight)
            for count in [1, 2, 256] {
                let input = MLXArray.ones([1, count, 64])
                #expect(bounded(input).asArray(Float.self) == source(input).asArray(Float.self))
            }
        }
    }

    private func load(speculative: Bool) async throws -> ModelContainer {
        let state = store.state()
        try #require(state.isInstalled)
        try await governor.authorizeLoad(weightsBytes: state.weightsBytes)
        Memory.cacheLimit = min(Memory.cacheLimit, 64 * 1024 * 1024)
        let loader = SwiftTransformersTokenizerLoader(directory: store.directory)
        let config = LiveMLXModelLoader().configuration(from: store.directory, vision: false)
        var context = try await LLMModelFactory.shared._load(configuration: config, tokenizerLoader: loader)
        if speculative {
            context.processor = ProfileProcessor(base: context.processor)
        }
        return ModelContainer(context: context)
    }

    // spec: SPEC-037-AC2
    // spec: SPEC-041-AC1
    // spec: SPEC-041-AC2
    // spec: SPEC-041-AC3
    @Test(.enabled(if: FileManager.default.fileExists(atPath: build.appendingPathComponent("run-profile").path)))
    func paired() async throws {
        let path = try String(contentsOf: Self.build.appendingPathComponent("run-profile"), encoding: .utf8)
        let pin = try #require(store.spec.pin)
        let start = ContinuousClock.now
        _ = try await load(speculative: !path.isEmpty)
        let cold = seconds(start)
        Memory.clearCache()
        let reload = ContinuousClock.now
        let model = try await load(speculative: !path.isEmpty)
        var report = RunProfile(revision: pin.revision, initialLoad: cold, warmReload: seconds(reload))
        print("Profile revision", report.revision, "initial load", report.initialLoad, "warm reload", report.warmReload)
        let output = Self.build.appendingPathComponent(path.isEmpty ? "response-profile.json" : "mtp-profile.json")
        if !path.isEmpty { Memory.cacheLimit = min(Memory.cacheLimit, 16 * 1024 * 1024) }
        var fixtures = requests()
        let tokenizer = await model.tokenizer
        var grammar = ToolGrammar()
        for _ in 0 ..< 3 {
            for index in fixtures.indices {
                if let tools = fixtures[index].tools, fixtures[index].constraint == nil {
                    let vocabulary = try await ToolGrammar.prepare(tokenizer).value
                    fixtures[index].constraint = try grammar.processor(tools, vocabulary: vocabulary, eos: #require(tokenizer.eosTokenId))
                }
                let fixture = fixtures[index]
                let samples = try await compare(model, fixture: fixture, revision: pin.revision, path: path)
                report.samples += samples
                report.summarize()
                try JSONEncoder().encode(report).write(to: output, options: .atomic)
                print("Profile", fixture.workload, samples.map { ($0.mode, $0.cached, $0.elapsed, $0.accepted) })
            }
        }
        #expect(report.samples.count == (path.isEmpty ? 27 : 18))
        #expect(!report.samples.contains { $0.mode == "mtp" && $0.fallback })
        let controls = report.samples.filter { $0.mode == "control" }
        #expect(controls.filter(\.outcome.correct).count == 9)
    }

    private func requests() -> [RequestFixture] {
        let tool = ToolDefinition(
            name: "read",
            description: "Read a file.",
            schema: JSONSchema(properties: ["path": .init(type: "string", description: "File")], required: ["path"]),
            tier: .readOnly
        )
        return [
            RequestFixture(workload: "short", prompt: "Reply only OK.", expected: "OK"),
            RequestFixture(workload: "recall", prompt: "Repeat the code only.", expected: "K7842"),
            RequestFixture(
                workload: "dependent",
                prompt: "Read sample.txt and reply only with its contents.",
                expected: "N421",
                tools: MLXMessageMapper.upstreamToolSpecs(from: [tool])
            )
        ]
    }

    private func speculation(_ path: String, tokenizer: any MLXLMCommon.Tokenizer) async throws -> SpeculativeDecodingConfig {
        let directory = Self.build.deletingLastPathComponent().appendingPathComponent(path)
        let probe = SystemMemoryProbe().snapshot()
        try #require(probe.availableBytes > 500_000_000)
        try await governor.authorizeLoad(weightsBytes: store.state().weightsBytes + 86_701_040)
        await Qwen35TextMTPRegistration.register()
        let loader = TargetTokenizer(tokenizer: tokenizer)
        let draft = try await MTPDrafterModelFactory.shared.loadContainer(from: directory, using: loader)
        return try SpeculativeDecodingConfig(mtpDrafter: draft, blockSize: 2)
    }

    private func compare(_ model: ModelContainer, fixture: RequestFixture, revision: String, path: String) async throws -> [Observation] {
        let tokenizer = await model.tokenizer
        let configuration = await model.configuration
        let prefix = "Remember the code K7842. Reply only OK."
        let scope = PrefixScope(model: revision, workspace: UUID(), tools: fixture.tools == nil ? [] : ["read"], prefix: prefix)
        var parameters = InferenceSettings.default(for: store.spec).generateParameters()
        parameters.temperature = 0
        parameters.maxTokens = 1024
        let standard = LiveMLXLoadedModel.generationComponents(configuration: configuration, tokenizer: tokenizer)
        let seed = ChatSession(model, generateParameters: parameters, components: standard)
        let reply = try await seed.respond(to: prefix)
        if !path.isEmpty { await seed.clear() }
        let history: [Chat.Message] = [.user(prefix), .assistant(reply)]
        var rows: [Observation] = []
        for mode in path.isEmpty ? ["control", "reuse", "reduced"] : ["control", "mtp"] {
            var components = standard
            if mode == "reduced" {
                let reasoning = try #require(configuration.reasoningConfig)
                let budget = try ThinkingBudgetConfiguration(maximumTokenCount: 128, minimumAnswerTokenCount: 256)
                components = try GenerationComponents().applyingThinkingBudget(budget, reasoning: reasoning, tokenizer: tokenizer)
            }
            if let mask = fixture.constraint {
                components = components.appendingLogitProcessor { mask.copy() }
            }
            let draft = mode == "mtp" ? try await speculation(path, tokenizer: tokenizer) : nil
            if draft != nil { try await ProfilePrefill.configure(model, speculative: true) }
            let session = mode == "reuse" ? await seed.fork(history: history) : ChatSession(
                model,
                history: history,
                speculativeDecoding: draft,
                generateParameters: parameters
            )
            session.components = components
            session.tools = fixture.tools
            let monitor = ProfilePeak.monitor()
            defer { monitor.cancel() }
            let candidate = draft.map { ProfileSession(model: model, parameters: parameters, draft: $0) }
            var row = try await measure(session, fixture: fixture, mode: mode, candidate: candidate, history: history)
            monitor.cancel()
            row.peakMB = try await monitor.value.including(eventMB: row.peakMB)
            if draft != nil { try await ProfilePrefill.configure(model, speculative: false) }
            row.accepted = row.outcome.correct && !row.outcome.truncated && row.outcome.toolValid
            if mode == "reuse" {
                row.accepted = row.accepted && scope.permitsReuse(from: scope, cachedTokens: row.cached, peakMB: row.peakMB)
            } else if mode == "reduced", let control = rows.first {
                row.accepted = row.accepted && row.outcome.preserves(control.outcome)
            }
            rows.append(row)
        }
        return rows
    }

    private func measure(
        _ session: ChatSession,
        fixture: RequestFixture,
        mode: String,
        candidate: ProfileSession?,
        history: [Chat.Message]
    ) async throws -> Observation {
        let start = ContinuousClock.now
        var row = Observation(workload: fixture.workload, mode: mode)
        var output = ""
        var prompt = Chat.Message.user(fixture.prompt)
        var transcript = history + [prompt]
        var calls = 0
        for turn in 0 ... (fixture.tools == nil ? 0 : 1) {
            let events: AsyncThrowingStream<Generation, Error> = if let candidate {
                try await candidate.stream(transcript, components: session.components, tools: fixture.tools)
            } else {
                session.streamDetails(to: [prompt])
            }
            for try await event in events {
                if row.first == 0 { row.first = seconds(start) }
                try await governor.checkRSS()
                row.peakMB = await max(row.peakMB, Double(governor.currentRSSBytes()) / 1e6)
                switch event {
                case .reasoning:
                    row.firstReasoning = row.firstReasoning ?? seconds(start)
                case let .chunk(text):
                    row.firstAnswer = row.firstAnswer ?? seconds(start)
                    output += text
                case let .toolCall(call):
                    calls += 1
                    let mapped = MLXMessageMapper.toolCall(from: call)
                    guard turn == 0, calls == 1, fixture.tools != nil, mapped.name == "read",
                          mapped.arguments == .object(["path": .string("sample.txt")])
                    else {
                        row.outcome.toolValid = false
                        return row
                    }
                    prompt = .tool("N421", id: call.id, name: "read")
                    transcript.append(.assistant(output, toolCalls: [call]))
                    transcript.append(prompt)
                case let .info(info):
                    row.record(info, turn: turn)
                case .rejectedToolCall, .steering: row.outcome.toolValid = false
                }
            }
            if calls == 0 { break }
        }
        row.elapsed = seconds(start)
        row.outcome.toolValid = row.outcome.toolValid && calls == (fixture.tools == nil ? 0 : 1)
        row.outcome.correct = row.outcome.toolValid && output.trimmingCharacters(in: .whitespacesAndNewlines) == fixture.expected
        return row
    }

    private func seconds(_ start: ContinuousClock.Instant) -> Double {
        let duration = start.duration(to: .now).components
        return Double(duration.seconds) + Double(duration.attoseconds) / 1e18
    }
}
