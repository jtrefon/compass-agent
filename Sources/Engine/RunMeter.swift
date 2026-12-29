import Foundation

struct RunLimits: Sendable {
    var tokens = 131_072
    var tools = 32
    var bytes = 262_144
    var duration = Duration.seconds(300)
    var repetitions = 3
}

enum RunLimit: Error, Equatable, LocalizedError {
    case tokens, tools, bytes, deadline, empty, compaction
    case duplicate(String)

    var errorDescription: String? {
        switch self {
        case let .duplicate(name): "Repeated tool call stopped: \(name)"
        case .empty: "The model returned an empty answer."
        default: "Run budget reached (\(self))."
        }
    }

    var reason: String {
        if case .duplicate = self { return "duplicate" }
        return String(describing: self)
    }
}

struct RunReport: Codable, Sendable {
    let stop: String
    let tools: Int
    let repeats: Int
    let cached: Int
    let estimate: Int
    let bytes: Int
    let iterations: Int
    let durationMs: Int
    let usage: TokenUsage

    var summary: String {
        let outcome = ["completed", "cancelled"].contains(stop) ? stop : "failed"
        return "outcome=\(outcome) iterations=\(iterations) stop=\(stop) tools=\(tools) repeats=\(repeats)"
            + " cached=\(cached) estimate=\(estimate) bytes=\(bytes)"
            + " tokens=\(usage.inputTokens)/\(usage.outputTokens) durationMs=\(durationMs)"
    }
}

struct RunMeter {
    let limits: RunLimits
    private var previous: ToolCall?
    private var repeats = 0
    private var calls = 0
    private var tokens = 0
    private var bytes = 0
    private var compacted = false
    var cached = 0

    init(limits: RunLimits = RunLimits()) { self.limits = limits }

    func snapshot(stop: String, iterations: Int, duration: Int, usage: TokenUsage) -> RunReport {
        RunReport(
            stop: stop,
            tools: calls,
            repeats: repeats,
            cached: cached,
            estimate: tokens,
            bytes: bytes,
            iterations: iterations,
            durationMs: duration,
            usage: usage
        )
    }

    mutating func begin(_ call: ToolCall) throws {
        guard calls < limits.tools else { throw RunLimit.tools }
        repeats = previous?.name == call.name && previous?.arguments == call.arguments ? repeats + 1 : 1
        guard repeats < limits.repetitions else { throw RunLimit.duplicate(call.name) }
        previous = call
        calls += 1
    }

    mutating func charge(tokens count: Int) throws {
        tokens += count
        guard tokens <= limits.tokens else { throw RunLimit.tokens }
    }

    mutating func consume(_ result: String) throws {
        bytes += result.utf8.count
        guard bytes <= limits.bytes else { throw RunLimit.bytes }
    }

    mutating func compact() throws {
        guard !compacted else { throw RunLimit.compaction }
        compacted = true
    }

    func finish(_ message: ChatMessage) throws {
        if message.toolCalls.isEmpty, message.content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            throw RunLimit.empty
        }
    }
}
