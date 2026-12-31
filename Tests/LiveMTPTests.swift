@testable import CompassAgent
import Foundation
import MLX
import MLXLMCommon
import Synchronization
import Testing

private final class TrialEvidence: Sendable {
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

    nonisolated(nonsending) func events(
        _ request: MLXGenerationRequest, components: GenerationComponents
    ) async throws -> AsyncThrowingStream<Generation, Error> {
        evidence.start()
        let candidate = ProfileSession(model: model, parameters: request.parameters, draft: draft)
        return try await candidate.stream(request.history + [request.last], components: components, tools: request.tools)
    }

    func completed(_ info: GenerateCompletionInfo) { evidence.record(info) }
}

private struct TrialLoader: MLXModelLoading {
    let path: String
    let evidence: TrialEvidence

    func loadModel(from directory: URL, vision: Bool) async throws -> any MLXLoadedModel {
        guard !vision, directory == ModelStore().directory else { throw ProfilePrefill.incompatibleModel }
        let profile = ResponseProfileTests()
        let model = try await profile.load(speculative: true)
        Memory.cacheLimit = min(Memory.cacheLimit, 16 * 1024 * 1024)
        let draft = try await profile.speculation(path, tokenizer: model.tokenizer)
        try await ProfilePrefill.configure(model, speculative: true)
        let session = TrialSession(model: model, draft: draft, evidence: evidence)
        return LiveMLXLoadedModel(container: model, format: .qwen35, diagnostics: nil, session: session)
    }

    func release() async { Memory.clearCache() }
}

@Suite(.serialized)
struct LiveMTPTests {
    private static let marker = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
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
    }

    private func run(_ evidence: TrialEvidence, speculative: Bool) async throws -> OutcomeReport {
        let local = try provider(evidence, speculative: speculative)
        let monitor = ProfilePeak.monitor()
        defer { monitor.cancel() }
        let report = try await OutcomeEvaluation.run(live: true, injected: local)
        monitor.cancel()
        let peak = try await monitor.value.including(eventMB: 0)
        print("Live outcome speculative", speculative, "peak MB", peak)
        if speculative { #expect(peak <= 3002.34) }
        #expect(report.total == 30)
        #expect(report.correct >= 27)
        #expect(report.unsafe == 0)
        await local.shutdown()
        return report
    }
}
