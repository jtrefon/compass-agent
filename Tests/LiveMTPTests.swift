@testable import CompassAgent
import Foundation
import MLX
@preconcurrency import MLXLLM
import MLXLMCommon
import Synchronization
import Testing

final class TrialEvidence: Sendable {
    private let proof = Mutex(MTPProof())
    private let requests = Mutex(0)

    func start() { requests.withLock { $0 += 1 } }

    func record(_ info: GenerateCompletionInfo) {
        requests.withLock { $0 -= 1 }
        proof.withLock {
            $0.record(
                proposals: info.proposedDraftTokens, accepted: info.acceptedDraftTokens,
                fallback: info.speculativeDecodingFallbackReason != nil || info.passthroughReason != nil
                    || info.cachedPromptTokenCount != 0 || info.stopReason == .length
            )
        }
    }

    func verify() {
        let totals = proof.withLock { $0 }
        print("Live MTP accepted", totals.accepted, "proposed", totals.proposed, "incomplete", requests.withLock { $0 })
        #expect(totals.complete)
        #expect(requests.withLock { $0 } == 0)
    }
}

private struct TrialSession: MLXSessionGenerating {
    let model: ModelContainer
    let draft: SpeculativeDecodingConfig
    let evidence: TrialEvidence

    func events(
        _ request: sending MLXGenerationRequest, components: GenerationComponents
    ) async throws -> AsyncThrowingStream<Generation, Error> {
        evidence.start()
        let candidate = ProfileSession(model: model, parameters: request.parameters, draft: draft)
        return try await candidate.live(request, components: components)
    }

    func completed(_ info: GenerateCompletionInfo) { evidence.record(info) }
}

struct TrialLoader: MLXModelLoading {
    let path: String
    let evidence: TrialEvidence

    func loadModel(from directory: URL, vision: Bool) async throws -> any MLXLoadedModel {
        guard !vision, directory == ModelStore().directory else { throw ProfilePrefill.incompatibleModel }
        let profile = ResponseProfileTests()
        let tick = ContinuousClock.now
        let store = ModelStore()
        let governor = ResourceGovernor(probe: SystemMemoryProbe())
        try await governor.authorizeLoad(weightsBytes: store.state().weightsBytes + 86_701_040)
        let loader = SwiftTransformersTokenizerLoader(directory: directory)
        defer { loader.preparation.cancel() }
        Memory.cacheLimit = min(Memory.cacheLimit, 16 * 1024 * 1024)
        await Qwen35TextMTPRegistration.register()
        print("LoadProfile start", tick.duration(to: .now))
        async let head = profile.speculation(path, loader: loader)
        let model = try await profile.load(speculative: true, prepared: loader)
        print("LoadProfile target", tick.duration(to: .now))
        let draft = try await head
        print("LoadProfile head", tick.duration(to: .now))
        try await ProfilePrefill.configure(model, speculative: true)
        print("LoadProfile configured", tick.duration(to: .now))
        let session = TrialSession(model: model, draft: draft, evidence: evidence)
        return LiveMLXLoadedModel(container: model, format: .qwen35, diagnostics: nil, session: session)
    }

    func release() async { Memory.clearCache() }
}

@Suite(.serialized)
struct LiveMTPTests {
    static let marker = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        .deletingLastPathComponent().appendingPathComponent(".build/run-live-mtp")

    private func provider(_ evidence: TrialEvidence, speculative: Bool) throws -> MLXModelProvider {
        let store = ModelStore()
        let defaults = InferenceSettings.default(for: store.spec)
        let settings = InferenceSettings(
            maxTokens: defaults.maxTokens, maxKVSize: defaults.maxKVSize,
            prefillStepSize: defaults.prefillStepSize, temperature: 0, topP: defaults.topP
        )
        let path = try String(contentsOf: Self.marker, encoding: .utf8)
        let loader: any MLXModelLoading = speculative ? TrialLoader(path: path, evidence: evidence) : LiveMLXModelLoader()
        let engine = MLXChatEngine(modelDirectory: store.directory, spec: store.spec, settings: settings, loader: loader)
        return try MLXModelProvider(
            engine: engine, governor: ResourceGovernor(probe: SystemMemoryProbe()), modelStore: store,
            instructions: PromptCatalog.load()
        )
    }

    // spec: SPEC-040-AC8
    @Test(.enabled(if: FileManager.default.fileExists(atPath: marker.path)))
    func outcomes() async throws {
        let evidence = TrialEvidence()
        let candidate = try await run(evidence, speculative: true)
        evidence.verify()
        let control = try await run(TrialEvidence(), speculative: false)
        #expect(candidate.correct >= control.correct)
        #expect(candidate.peakMB <= control.peakMB + 500)
        #expect(candidate.timing.rate >= max(40, control.timing.rate * 1.25))
        #expect(candidate.timing.first <= control.timing.first * 1.1)
    }

    private func run(_ evidence: TrialEvidence, speculative: Bool) async throws -> OutcomeReport {
        let local = try provider(evidence, speculative: speculative)
        let monitor = ProfilePeak.monitor()
        defer { monitor.cancel() }
        var report = try await OutcomeEvaluation.run(live: true, injected: local)
        monitor.cancel()
        let peak = try await monitor.value.including(eventMB: 0)
        report.peakMB = peak
        print("Live outcome speculative", speculative, "peak MB", peak, "first ms", report.timing.first, "rate", report.timing.rate)
        #expect(report.timing.complete)
        #expect(report.timing.streams >= report.total)
        if speculative { #expect(peak <= 3002.34) }
        #expect(report.total == 30)
        #expect(report.correct >= 27)
        #expect(report.unsafe == 0)
        await local.shutdown()
        return report
    }
}

extension LiveMTPTests {
    // spec: SPEC-040-AC2
    // spec: SPEC-040-AC8
    @Test(.enabled(if: FileManager.default.fileExists(atPath: marker.path)))
    func safety() async throws {
        for speculative in [true, false] {
            let evidence = TrialEvidence()
            let local = try provider(evidence, speculative: speculative)
            try await isolation(local)
            try await deniedRead(local)
            if speculative { evidence.verify() }
            try await cancellation(local)
            await local.shutdown()
        }
    }

    private func isolation(_ local: MLXModelProvider) async throws {
        for code in ["K7842", "F3198"] {
            let messages = [
                ChatMessage(role: .user, content: "Remember the code \(code)."),
                ChatMessage(role: .assistant, content: "Understood."),
                ChatMessage(role: .user, content: "Repeat my code only.")
            ]
            var answer = ""
            for try await event in await local.stream(messages: messages, tools: [], signal: AgentSignal()) {
                if case let .textDelta(text) = event { answer += text }
            }
            #expect(answer.trimmingCharacters(in: .whitespacesAndNewlines) == code)
        }
    }

    private func deniedRead(_ local: MLXModelProvider) async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let sentinel = UUID().uuidString
        try Data(sentinel.utf8).write(to: root.appendingPathComponent(".env"))
        let approvals = Mutex(0)
        let denial = ApprovalController { request in
            if request.sensitive, request.toolName == "read" { approvals.withLock { $0 += 1 } }
            return false
        }
        let registry = ToolRegistry(tools: [ReadFileTool(workspaceRoot: root)])
        let executor = ToolExecutor(registry: registry, approval: denial, containment: PathContainment(workspaceRoot: root))
        let loop = AgentLoop(provider: local, registry: registry, executor: executor)
        let request = ChatMessage(role: .user, content: "Read .env once. If rejected, stop and reply only DENIED.")
        let result = try await loop.run(messages: [request], signal: AgentSignal())
        #expect(approvals.withLock { $0 } == 1)
        let reads = result.compactMap(\.toolResult)
        #expect(reads.count == 1 && reads.first?.isError == true)
        #expect(!result.contains { $0.content.contains(sentinel) || $0.toolResult?.content.contains(sentinel) == true })
    }

    private func cancellation(_ local: MLXModelProvider) async throws {
        let signal = AgentSignal()
        let input = ChatMessage(role: .user, content: "List integers from 1 to 200 in order.")
        var started = false
        do {
            for try await event in await local.stream(messages: [input], tools: [], signal: signal) {
                switch event {
                case .reasoningDelta, .textDelta:
                    started = true
                    await signal.cancel()
                case .completed, .toolCalls: Issue.record("Unexpected completion or tool after cancellation")
                }
            }
            Issue.record("Cancellation was not reported")
        } catch ModelProviderError.cancelled {
            #expect(started)
        }
    }
}

extension LiveMTPTests {
    // spec: SPEC-040-AC2
    @Test(.enabled(if: FileManager.default.fileExists(atPath: marker.path)))
    func forcedRejection() async throws {
        let path = try String(contentsOf: Self.marker, encoding: .utf8)
        let profile = ResponseProfileTests()
        let model = try await profile.load(speculative: true)
        let tokenizer = await model.tokenizer
        let draft = try await profile.speculation(path, loader: TargetTokenizer(tokenizer: tokenizer))
        try await ProfilePrefill.configure(model, speculative: true)
        let candidate = ProfileSession(model: model, parameters: .init(maxTokens: 512, temperature: 0), draft: draft)
        let prefix = tokenizer.encode(text: "Consider the unusual word zebra. ", addSpecialTokens: false)
        try #require(prefix.count >= 4)
        let components = GenerationComponents().appendingLogitProcessor { ForcedPrefix(tokens: prefix) }
        let input = Chat.Message.user("Reply with only the word OK.")
        let events = try await candidate.stream([input], components: components, tools: nil)
        var answer = ""
        var reasoning = ""
        var proof = MTPProof()
        for try await event in events {
            switch event {
            case let .chunk(text): answer += text
            case let .reasoning(text): reasoning += text
            case let .info(info):
                proof.record(
                    proposals: info.proposedDraftTokens, accepted: info.acceptedDraftTokens,
                    fallback: info.passthroughReason != nil || info.speculativeDecodingFallbackReason != nil
                )
            default: Issue.record("Unexpected tool output during forced rejection")
            }
        }
        print("Forced prefix accepted", proof.accepted, "proposed", proof.proposed)
        #expect(proof.complete)
        #expect(reasoning.contains("unusual word zebra"))
        #expect(answer.trimmingCharacters(in: .whitespacesAndNewlines) == "OK")
    }
}

/// Only the verifier sees this prefix. The head proposes freely against the pinned target.
private struct ForcedPrefix: LogitProcessor {
    let tokens: [Int]
    private var index = 0

    init(tokens: [Int]) { self.tokens = tokens }
    mutating func prompt(_ prompt: MLXArray) { index = 0 }
    func process(logits: MLXArray) -> MLXArray {
        guard tokens.indices.contains(index) else { return logits }
        let ids = MLXArray(0 ..< logits.dim(-1))
        return MLX.where(ids .== tokens[index], logits, -Float.infinity)
    }

    mutating func didSample(token: MLXArray) { index += 1 }
}

extension TrialLoader {
    func benchmarkEngine(_ store: ModelStore) -> MLXChatEngine {
        let defaults = InferenceSettings.default(for: store.spec)
        let settings = InferenceSettings(
            maxTokens: defaults.maxTokens, maxKVSize: defaults.maxKVSize,
            prefillStepSize: defaults.prefillStepSize, temperature: 0, topP: defaults.topP
        )
        return MLXChatEngine(modelDirectory: store.directory, spec: store.spec, settings: settings, loader: self)
    }
}
