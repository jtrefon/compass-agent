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
        var decodeSeconds: Double
        var decodeTokPerSecond: Double
        var outputTokens: Int
    }

    private struct CoreMetrics: Codable {
        var loadSeconds: Double
        var ttftSeconds: Double
        var decodeTokPerSecond: Double
        var peakRSSMB: Double
    }

    private struct BenchmarkResults: Codable {
        var generatedAt: String
        var configuration: String
        var model: String
        var metrics: CoreMetrics
        var sessions: [SessionRecord]
    }

    @Test("records load time, TTFT, decode rate, and peak RSS", .enabled(if: enabled))
    func recordsCoreMetrics() async throws {
        let setup = try await makeSetup()
        var sessions: [SessionRecord] = []
        for prompt in Self.prompts {
            try await sessions.append(measure(name: prompt.name, content: prompt.content, tools: [], setup: setup))
        }
        let ttft = sessions.map(\.ttftSeconds).reduce(0, +) / Double(sessions.count)
        let decode = sessions.map(\.decodeTokPerSecond).reduce(0, +) / Double(sessions.count)
        let peakMB = Double(setup.probe.currentRSSBytes()) / 1_000_000
        let results = BenchmarkResults(
            generatedAt: Self.timestamp(),
            configuration: Self.buildConfiguration,
            model: setup.store.directory.lastPathComponent,
            metrics: CoreMetrics(
                loadSeconds: setup.loadSeconds,
                ttftSeconds: ttft,
                decodeTokPerSecond: decode,
                peakRSSMB: peakMB
            ),
            sessions: sessions
        )
        try Self.write(results)
        print(
            "[benchmark] config=\(results.configuration) model=\(results.model) at \(results.generatedAt)"
        )
        print(
            "[benchmark] load=\(results.metrics.loadSeconds)s ttft=\(results.metrics.ttftSeconds)s "
                + "decode=\(results.metrics.decodeTokPerSecond)tok/s rss=\(results.metrics.peakRSSMB)MB "
                + "sessions=\(results.sessions.count)"
        )
        for session in results.sessions {
            print(
                "[benchmark] \(session.name): ttft=\(session.ttftSeconds)s "
                    + "decode=\(session.decodeTokPerSecond)tok/s over \(session.decodeSeconds)s "
                    + "(\(session.outputTokens) tok)"
            )
        }
        #expect(sessions.count == Self.prompts.count)
    }

    @Test("multi-turn tool session stays under the RSS ceiling", .enabled(if: enabled))
    func memoryGuardHoldsUnderLoad() async throws {
        let setup = try await makeSetup()
        var history: [ChatMessage] = []
        var peakBytes = setup.probe.currentRSSBytes()
        for prompt in Self.prompts {
            history.append(ChatMessage(role: .user, content: prompt.content))
            let session = try await measure(
                name: prompt.name,
                content: prompt.content,
                tools: [Self.readTool],
                setup: setup,
                history: history
            )
            history.append(ChatMessage(role: .assistant, content: "turn \(prompt.name) ok (\(session.outputTokens) tokens)"))
            peakBytes = max(peakBytes, setup.probe.currentRSSBytes())
        }
        let ceiling = await setup.governor.rssCeilingBytes()
        #expect(peakBytes <= ceiling, "peak RSS \(peakBytes / 1_000_000) MB exceeded ceiling \(ceiling / 1_000_000) MB")
    }

    private struct Setup {
        var store: ModelStore
        var governor: ResourceGovernor
        var provider: MLXModelProvider
        var probe: SystemMemoryProbe
        var loadSeconds: Double
    }

    private func makeSetup() async throws -> Setup {
        let store = ModelStore()
        #expect(store.state().isInstalled, "pinned model is not installed at \(store.directory.path)")
        let probe = SystemMemoryProbe()
        let governor = ResourceGovernor(probe: probe)
        let engine = MLXChatEngine(modelDirectory: store.directory, spec: ModelCatalog.default)
        let started = ContinuousClock.now
        try await engine.load()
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
            probe: probe,
            loadSeconds: Self.seconds(started.duration(to: ContinuousClock.now))
        )
    }

    private func measure(
        name: String,
        content: String,
        tools: [ToolDefinition],
        setup: Setup,
        history: [ChatMessage] = []
    ) async throws -> SessionRecord {
        var samples: [(ContinuousClock.Instant, ModelEvent)] = []
        let started = ContinuousClock.now
        let stream = await setup.provider.stream(
            messages: history + [ChatMessage(role: .user, content: content)],
            tools: tools,
            signal: AgentSignal()
        )
        for try await event in stream {
            samples.append((ContinuousClock.now, event))
        }
        // Thinking models stream reasoning deltas before answer deltas; TTFT is the
        // first delta of either kind and the decode rate spans all deltas, so the
        // rate reflects real generation pace instead of the answer-only window.
        let deltas = samples.filter { sample in
            if case .textDelta = sample.1 { return true }
            if case .reasoningDelta = sample.1 { return true }
            return false
        }
        let usage = samples.compactMap { sample -> TokenUsage? in
            if case let .completed(reported) = sample.1 { return reported }
            return nil
        }.first
        let ttft: Double
        let decodeSeconds: Double
        if let first = deltas.first?.0, let last = deltas.last?.0 {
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
            decodeSeconds: decodeSeconds,
            decodeTokPerSecond: rate,
            outputTokens: outputTokens
        )
    }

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
        let formatter = ISO8601DateFormatter()
        return formatter.string(from: Date())
    }

    private static func write(_ results: BenchmarkResults) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let target = repositoryRoot.appendingPathComponent(".build/benchmark-results.json")
        try encoder.encode(results).write(to: target)
    }
}
