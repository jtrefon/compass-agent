@testable import CompassAgent
import Foundation
import Testing

/// Gated real-weight performance benchmark (SPEC-023). Runs only when
/// COMPASS_RUN_BENCHMARKS=1 or the .build/run-benchmark marker exists, which
/// Scripts/benchmark.sh sets for Release runs. Weight-free suites never load
/// weights. Records load time, TTFT, decode rate, and peak RSS to
/// .build/benchmark-results.json for comparison against the BENCHMARKS.md
/// baseline (SPEC-023-AC1/AC2/AC4).
@Suite("LocalBenchmark", .serialized)
struct LocalBenchmarkTests {
    private static let enabled: Bool = {
        if ProcessInfo.processInfo.environment["COMPASS_RUN_BENCHMARKS"] == "1" { return true }
        let marker = repositoryRoot.appendingPathComponent(".build/run-benchmark")
        return FileManager.default.fileExists(atPath: marker.path)
    }()

    private static var repositoryRoot: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
    }

    private static var trialMarker: URL { repositoryRoot.appendingPathComponent(".build/run-mtp-benchmark") }

    /// Fixed prompt set (SPEC-023-AC1): short chat, recall, structured tool use.
    private static let prompts: [(name: String, content: String)] = [
        ("short", "Reply with exactly: benchmark-ok"),
        ("recall", "What is 17 * 23? Answer with the number only."),
        ("tool", "Call the read tool with path 'sample.txt'. Do not answer in text first.")
    ]

    private static let readTool = ToolDefinition(
        name: "read",
        description: "Read a text file inside the workspace.",
        schema: JSONSchema(
            properties: ["path": .init(type: "string", description: "Workspace-relative path")],
            required: ["path"]
        ),
        tier: .readOnly
    )

    private struct SessionRecord: Codable {
        var name: String
        var ttftSeconds: Double
        var answerSeconds: Double?
        var peakBytes: Int64
        var decodeSeconds: Double
        var decodeTokPerSecond: Double
        var outputTokens: Int
    }

    private struct CoreMetrics: Codable {
        var loadSeconds: Double
        var ttftSeconds: Double
        var toolTTFTSeconds: Double
        var decodeTokPerSecond: Double
        var peakRSSMB: Double
    }

    private struct BenchmarkResults: Codable {
        var initialLoadSeconds: Double
        var revision: String
        var generatedAt: String
        var configuration: String
        var model: String
        var metrics: CoreMetrics
        var sessions: [SessionRecord]
    }

    @Test("records load time, TTFT, decode rate, and peak RSS", .enabled(if: enabled))
    func recordsCoreMetrics() async throws {
        let setup = try await makeSetup(measureReload: true)
        var sessions: [SessionRecord] = []
        for prompt in Self.prompts {
            let tools = prompt.name == "tool" ? [Self.readTool] : []
            try await sessions.append(measure(name: prompt.name, content: prompt.content, tools: tools, setup: setup))
        }
        let toolTTFT = sessions.map(\.ttftSeconds).reduce(0, +) / 3
        let toolDecode = sessions.map(\.decodeTokPerSecond).reduce(0, +) / 3
        // Repeat the third prompt without a tool schema to preserve the original comparison.
        let control = try await measure(name: "control", content: Self.prompts[2].content, tools: [], setup: setup)
        let original = Array(sessions.prefix(2)) + [control]
        let ttft = original.map(\.ttftSeconds).reduce(0, +) / 3
        let decode = min(toolDecode, original.map(\.decodeTokPerSecond).reduce(0, +) / 3)
        sessions.append(control)
        let peakMB = Double(sessions.map(\.peakBytes).max() ?? 0) / 1_000_000
        let results = try BenchmarkResults(
            initialLoadSeconds: setup.initialLoadSeconds,
            revision: String(contentsOf: Self.repositoryRoot.appendingPathComponent(".build/run-benchmark"), encoding: .utf8),
            generatedAt: Self.timestamp(),
            configuration: Self.buildConfiguration,
            model: setup.store.directory.lastPathComponent,
            metrics: CoreMetrics(
                loadSeconds: setup.loadSeconds,
                ttftSeconds: ttft,
                toolTTFTSeconds: toolTTFT,
                decodeTokPerSecond: decode,
                peakRSSMB: peakMB
            ),
            sessions: sessions
        )
        #expect(results.initialLoadSeconds > 0)
        #expect(results.metrics.toolTTFTSeconds > 0)
        setup.trial?.verify()
        try Self.write(results)
        print(
            "[benchmark] revision=\(results.revision) config=\(results.configuration) model=\(results.model) at \(results.generatedAt)"
        )
        print(
            "[benchmark] load=\(results.metrics.loadSeconds)s ttft=\(results.metrics.ttftSeconds)s "
                + "decode=\(results.metrics.decodeTokPerSecond)tok/s rss=\(results.metrics.peakRSSMB)MB "
                + "sessions=\(results.sessions.count)"
        )
        for session in results.sessions {
            let answer = session.answerSeconds.map { "\($0)s" } ?? "none"
            print(
                "[benchmark] \(session.name): ttft=\(session.ttftSeconds)s answer=\(answer) "
                    + "decode=\(session.decodeTokPerSecond)tok/s over \(session.decodeSeconds)s "
                    + "(\(session.outputTokens) tok)"
            )
        }
        #expect(sessions.count == Self.prompts.count + 1)
    }

    @Test("multi-turn tool session stays under the RSS ceiling", .enabled(if: enabled))
    func memoryGuardHoldsUnderLoad() async throws {
        let setup = try await makeSetup()
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        try Data("benchmark-ok".utf8).write(to: root.appendingPathComponent("sample.txt"))
        let registry = ToolRegistry(tools: [ReadFileTool(workspaceRoot: root)])
        let executor = ToolExecutor(
            registry: registry, approval: ApprovalController(), containment: PathContainment(workspaceRoot: root)
        )
        let loop = AgentLoop(provider: setup.provider, registry: registry, executor: executor)
        var history: [ChatMessage] = []
        let sampler = Task {
            var peak = setup.probe.currentRSSBytes()
            while !Task.isCancelled {
                peak = max(peak, setup.probe.currentRSSBytes())
                try? await Task.sleep(for: .milliseconds(20))
            }
            return peak
        }
        defer { sampler.cancel() }
        for turn in 1 ... 20 {
            let prompt = turn == 1 ? Self.prompts[2].content : "Turn \(turn). Reply with just OK."
            history.append(ChatMessage(role: .user, content: prompt))
            history = try await loop.run(messages: history, signal: AgentSignal())
        }
        sampler.cancel()
        let peakBytes = await sampler.value
        #expect(history.contains { $0.toolResult?.content.contains("benchmark-ok") == true })
        setup.trial?.verify()
        let ceiling = await setup.governor.rssCeilingBytes()
        #expect(peakBytes <= ceiling, "peak RSS \(peakBytes / 1_000_000) MB exceeded ceiling \(ceiling / 1_000_000) MB")
    }

    private struct Setup {
        var store: ModelStore
        var governor: ResourceGovernor
        var provider: MLXModelProvider
        var trial: TrialEvidence?
        var probe: SystemMemoryProbe
        var initialLoadSeconds: Double
        var loadSeconds: Double
    }

    private func makeSetup(measureReload: Bool = false) async throws -> Setup {
        let store = ModelStore()
        #expect(store.state().isInstalled, "pinned model is not installed at \(store.directory.path)")
        let probe = SystemMemoryProbe()
        let governor = ResourceGovernor(probe: probe)
        let trial = FileManager.default.fileExists(atPath: Self.trialMarker.path) ? TrialEvidence() : nil
        let engine: MLXChatEngine
        if let trial {
            let path = try String(contentsOf: Self.trialMarker, encoding: .utf8)
            engine = try TrialLoader(path: path, evidence: trial).benchmarkEngine(store)
        } else {
            engine = MLXChatEngine(modelDirectory: store.directory, spec: ModelCatalog.default)
        }
        let started = ContinuousClock.now
        try await engine.load()
        let initialLoad = Self.seconds(started.duration(to: .now))
        var load = initialLoad
        if measureReload {
            await engine.unload()
            let reload = ContinuousClock.now
            try await engine.load()
            load = Self.seconds(reload.duration(to: .now))
        }
        let provider = MLXModelProvider(
            engine: engine,
            governor: governor,
            modelStore: store,
            instructions: "You are a concise benchmark assistant. Follow tool instructions exactly."
        )
        return Setup(
            store: store,
            governor: governor,
            provider: provider,
            trial: trial,
            probe: probe,
            initialLoadSeconds: initialLoad,
            loadSeconds: load
        )
    }

    private func measure(
        name: String,
        content: String,
        tools: [ToolDefinition],
        setup: Setup
    ) async throws -> SessionRecord {
        var samples: [(ContinuousClock.Instant, ModelEvent)] = []
        let started = ContinuousClock.now
        let stream = await setup.provider.stream(
            messages: [ChatMessage(role: .user, content: content)],
            tools: tools,
            signal: AgentSignal()
        )
        var peakBytes = setup.probe.currentRSSBytes()
        var answerSeconds: Double?
        var calls: [ToolCall] = []
        for try await event in stream {
            peakBytes = max(peakBytes, setup.probe.currentRSSBytes())
            if case .textDelta = event, answerSeconds == nil { answerSeconds = Self.seconds(started.duration(to: .now)) }
            if case let .toolCalls(batch) = event { calls += batch }
            samples.append((ContinuousClock.now, event))
        }
        if name == "tool" {
            #expect(calls.count == 1)
            #expect(calls.first?.name == "read")
            #expect(calls.first?.arguments == .object(["path": .string("sample.txt")]))
        } else {
            #expect(answerSeconds != nil)
        }
        // Thinking models stream reasoning deltas before answer deltas; TTFT is the
        // first delta of either kind and the decode rate spans all deltas, so the
        // rate reflects real generation pace instead of the answer-only window.
        let deltas = samples.filter { sample in
            if case .textDelta = sample.1 { return true }
            if case .reasoningDelta = sample.1 { return true }
            if case .toolCalls = sample.1 { return true }
            return false
        }
        let usage = samples.compactMap { sample -> TokenUsage? in
            if case let .completed(reported) = sample.1 { return reported }
            return nil
        }.first
        let ttft: Double
        let decodeSeconds: Double
        if let first = deltas.first?.0, let last = samples.last?.0 {
            ttft = Self.seconds(started.duration(to: first))
            decodeSeconds = Self.seconds(first.duration(to: last))
        } else {
            ttft = 0
            decodeSeconds = 0
        }
        let outputTokens = usage?.outputTokens ?? 0
        let rate = decodeSeconds > 0 ? Double(outputTokens) / decodeSeconds : 0
        return SessionRecord(
            name: name,
            ttftSeconds: ttft,
            answerSeconds: answerSeconds,
            peakBytes: peakBytes,
            decodeSeconds: decodeSeconds,
            decodeTokPerSecond: rate,
            outputTokens: outputTokens
        )
    }
}

extension LocalBenchmarkTests {
    private static func seconds(_ duration: Duration) -> Double {
        Double(duration.components.seconds) + Double(duration.components.attoseconds) / 1e18
    }

    private static var buildConfiguration: String {
        #if DEBUG
            "Debug"
        #else
            "Release"
        #endif
    }

    private static func timestamp() -> String {
        ISO8601DateFormatter().string(from: Date())
    }

    private static func write(_ results: BenchmarkResults) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let speculative = FileManager.default.fileExists(atPath: trialMarker.path)
        let target = repositoryRoot.appendingPathComponent(speculative ? ".build/mtp-benchmark.json" : ".build/benchmark-candidate.json")
        try encoder.encode(results).write(to: target)
    }
}
