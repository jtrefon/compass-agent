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
        #expect(meter.report.contains("tools=2"))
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
