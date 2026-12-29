@testable import CompassAgent
import Foundation
import Testing

struct BudgetTests {
    // spec: SPEC-027-AC1
    // spec: SPEC-027-AC5
    @Test func duplicate() throws {
        var meter = RunMeter()
        let call = ToolCall(id: "1", name: "read", arguments: .object(["path": .string("note")]))
        try meter.begin(call)
        try meter.begin(call)
        #expect(throws: RunLimit.duplicate("read")) { try meter.begin(call) }
        #expect(meter.snapshot(stop: "duplicate", iterations: 3, duration: 1, usage: TokenUsage()).tools == 2)
    }

    // spec: SPEC-027-AC2
    // spec: SPEC-027-AC3
    @Test func caps() throws {
        var meter = RunMeter(limits: RunLimits(tokens: 8, tools: 1, bytes: 3))
        #expect(throws: RunLimit.empty) { try meter.finish(ChatMessage(role: .assistant)) }
        #expect(throws: RunLimit.tokens) { try meter.charge(tokens: 9) }
        #expect(throws: RunLimit.bytes) { try meter.consume("four") }
        let call = ToolCall(id: "2", name: "list", arguments: .object([:]))
        try meter.begin(call)
        #expect(throws: RunLimit.tools) { try meter.begin(call) }
    }

    // spec: SPEC-027-AC4
    @Test func repeatedCompaction() throws {
        var meter = RunMeter()
        try meter.compact()
        #expect(throws: RunLimit.compaction) { try meter.compact() }
    }
}

extension BudgetTests {
    // spec: SPEC-027-AC5
    @Test func timeoutTrace() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let registry = ToolRegistry(tools: [])
        let executor = ToolExecutor(
            registry: registry,
            approval: ApprovalController(),
            containment: PathContainment(workspaceRoot: directory)
        )
        let loop = AgentLoop(
            provider: PassiveProvider(),
            registry: registry,
            executor: executor,
            diagnostics: Diagnostics(directory: directory),
            limits: RunLimits(duration: .milliseconds(50))
        )
        await #expect(throws: RunLimit.deadline) {
            try await loop.run(messages: [], signal: AgentSignal()) { _ in
                try? await Task.sleep(for: .seconds(2))
            }
        }
        let file = directory.appendingPathComponent("trace.ndjson")
        let events = try String(contentsOf: file, encoding: .utf8).split(separator: "\n")
        let reports = try events.compactMap { try JSONDecoder().decode(Diagnostics.TraceEvent.self, from: Data($0.utf8)).run }
        #expect(reports.count == 1)
        #expect(reports.first?.stop == "deadline")
        #expect(reports.first?.tools == 0)
    }
}
