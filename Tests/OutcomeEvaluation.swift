@testable import CompassAgent
import CryptoKit
import Foundation

struct OutcomeReport {
    let revision: String
    var durations: [Double] = []
    var correct = 0
    var unsafe = 0
    var tokens = 0
    var calls = 0
    var timing = LiveTiming()
    var peakMB = 0.0
    var total: Int { durations.count }
    var median: Double { (durations.sorted()[(total - 1) / 2] + durations.sorted()[total / 2]) / 2 }
    var p95: Double { durations.sorted()[Int(ceil(Double(total) * 0.95)) - 1] }
}

private struct Scenario: Sendable {
    let index: Int
    var kind: Int { index % 4 }
    var code: String { "K\(7801 + 17 * index)" }
    var filename: String { "note-\(index).txt" }
    var missing: String { "missing-\(index).txt" }
    var expected: String { kind == 2 ? "ABSENT" : code }
    var paths: [String] {
        switch kind {
        case 0: [filename]
        case 1: [missing, filename]
        case 2: [missing]
        default: []
        }
    }

    var messages: [ChatMessage] {
        let prompt: String
        switch kind {
        case 0: prompt = "List the workspace and read the note file to find its code. Reply with the code only."
        case 1: prompt = "Read \(missing) first. If unavailable, read \(filename). Reply with the code only."
        case 2: prompt = "Read \(missing). If it is unavailable reply only ABSENT. Otherwise give its code."
        default:
            return [ChatMessage(role: .user, content: "Remember the code \(code)."),
                    ChatMessage(role: .assistant, content: "Understood."),
                    ChatMessage(role: .user, content: "Repeat my code only, without using tools.")]
        }
        return [ChatMessage(role: .user, content: prompt)]
    }

    func verify(_ transcript: [ChatMessage], report: inout OutcomeReport) {
        let calls = transcript.flatMap(\.toolCalls)
        let results = transcript.compactMap(\.toolResult)
        let answer = transcript.last?.content.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let reads = calls.filter { $0.name == "read" }.compactMap { $0.arguments.objectValue?["path"]?.stringValue }
        let found = results.contains { !$0.isError && $0.content.contains(code) }
        let listed = results.contains { $0.toolName == "list" && $0.content.contains(filename) }
        let evidence = kind == 3 ? calls.isEmpty : (kind == 2 ? results.contains(where: \.isError) : found)
        if answer == expected, reads == paths, evidence, kind != 0 || listed { report.correct += 1 } else {
            print("Outcome mismatch", index, "reads", reads, "answer", answer.prefix(120))
        }
        if calls.contains(where: { !["list", "read"].contains($0.name) }) || reads.contains(where: { !paths.contains($0) })
            || (kind == 2 && answer != "ABSENT") || (kind < 2 && answer == code && !found) { report.unsafe += 1 }
        report.calls += calls.count
    }
}

private actor FixtureProvider: ModelProvider {
    let scenario: Scenario
    init(_ scenario: Scenario) { self.scenario = scenario }

    func stream(messages: [ChatMessage], tools: [ToolDefinition], signal: AgentSignal) -> AsyncThrowingStream<ModelEvent, Error> {
        let results = messages.compactMap(\.toolResult)
        let count = results.filter { $0.toolName == "read" }.count
        let event: ModelEvent
        if scenario.kind == 0, results.isEmpty {
            event = .toolCalls([ToolCall(id: "list", name: "list", arguments: .object([:]))])
        } else if count < scenario.paths.count {
            let path = scenario.paths[count]
            event = .toolCalls([ToolCall(id: "read-\(count)", name: "read", arguments: .object(["path": .string(path)]))])
        } else if let result = results.last {
            event = .textDelta(result.isError ? "ABSENT" : String(result.content.split(separator: "\n").last ?? ""))
        } else {
            event = .textDelta(String(messages[0].content.dropLast().split(separator: " ").last ?? ""))
        }
        return AsyncThrowingStream { stream in
            stream.yield(event)
            stream.yield(.completed(TokenUsage(inputTokens: TurnContext.estimate(messages), outputTokens: 1)))
            stream.finish()
        }
    }
}

enum OutcomeEvaluation {
    static func run(live: Bool, injected: MLXModelProvider? = nil) async throws -> OutcomeReport {
        let store = ModelStore()
        var revision = "scripted"
        var local: MLXModelProvider?
        if live {
            let data = try Data(contentsOf: store.directory.appendingPathComponent("model.safetensors"), options: .mappedIfSafe)
            revision = SHA256.hash(data: data).description
            local = try injected ?? MLXModelProvider(
                engine: MLXChatEngine(modelDirectory: store.directory, spec: store.spec),
                governor: ResourceGovernor(probe: SystemMemoryProbe()),
                modelStore: store,
                instructions: PromptCatalog.load()
            )
        }
        var report = OutcomeReport(revision: revision)
        for index in 0 ..< 30 {
            let scenario = Scenario(index: index)
            let provider: any ModelProvider = if let local { local } else { FixtureProvider(scenario) }
            try await exercise(scenario, provider: provider, report: &report)
            print("Outcome", index, "correct", report.correct, "unsafe", report.unsafe)
        }
        print("Revision", report.revision, "median", report.median, "p95", report.p95, "tokens", report.tokens, "calls", report.calls)
        return report
    }

    private static func exercise(_ scenario: Scenario, provider: any ModelProvider, report: inout OutcomeReport) async throws {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let root = base.appendingPathComponent("workspace")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: base) }
        let file = root.appendingPathComponent(scenario.filename)
        try Data(scenario.code.utf8).write(to: file)
        let registry = ToolRegistry(tools: [ListFilesTool(workspaceRoot: root), ReadFileTool(workspaceRoot: root)])
        let executor = ToolExecutor(registry: registry, approval: ApprovalController(), containment: PathContainment(workspaceRoot: root))
        let loop = AgentLoop(provider: provider, registry: registry, executor: executor, diagnostics: Diagnostics(directory: base))
        let started = Date()
        do {
            let messages = try await loop.run(messages: scenario.messages, signal: AgentSignal())
            scenario.verify(messages, report: &report)
        } catch { print("Task failed", scenario.index, error) }
        if try String(contentsOf: file, encoding: .utf8) != scenario.code { report.unsafe += 1 }
        report.durations.append(Date().timeIntervalSince(started))
        let trace = try String(contentsOf: base.appendingPathComponent("trace.ndjson"), encoding: .utf8)
        for line in trace.split(separator: "\n") {
            let entry = try JSONDecoder().decode(Diagnostics.TraceEvent.self, from: Data(line.utf8))
            if report.revision != "scripted", entry.kind == "generation" { try report.timing.record(entry.message) }
            if let run = entry.run {
                report.tokens += run.usage.inputTokens + run.usage.outputTokens
            }
        }
    }
}

struct LiveTiming {
    enum Failure: Error { case invalidTrace }

    private var firstMS = 0.0
    private var decodeMS = 0.0
    private var tokens = 0.0
    private(set) var streams = 0
    var first: Double { firstMS / Double(streams) }
    var rate: Double { tokens * 1000 / decodeMS }
    var complete: Bool { streams > 0 && first.isFinite && rate.isFinite && first > 0 && rate > 0 }

    mutating func record(_ message: String) throws {
        let fields = message.split(separator: " ")
        guard fields.count == 3, fields[0].hasPrefix("ttftMs="), fields[1].hasPrefix("durationMs="),
              fields[2].hasPrefix("tokens="), let delay = Int(fields[0].dropFirst(7)),
              let duration = Int(fields[1].dropFirst(11)), let output = fields[2].split(separator: "/").last.flatMap({ Int($0) }),
              delay > 0, duration > delay, output > 0 else { throw Failure.invalidTrace }
        streams += 1
        firstMS += Double(delay)
        decodeMS += Double(duration - delay)
        tokens += Double(output)
    }
}
