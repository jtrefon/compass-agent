@testable import CompassAgent
import Foundation
import Testing

struct ContextTests {
    // spec: SPEC-020-AC1
    // spec: SPEC-020-AC2
    @Test func precedence() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        try Data("general".utf8).write(to: root.appendingPathComponent("AGENTS.md"))
        try Data("specific".utf8).write(to: root.appendingPathComponent("COMPASS.md"))
        let rules = ProjectRules(root: root, directory: root.appendingPathComponent("support"))
        #expect(try rules.pinned().isEmpty)
        try rules.pin("personal")
        #expect(try rules.pinned() == "personal")
        let restored = try rules.read()
        #expect(restored == ["general", "specific", "personal"])
    }

    // spec: SPEC-020-AC3
    // spec: SPEC-020-AC4
    // spec: SPEC-029-AC3
    // spec: SPEC-029-AC4
    // spec: SPEC-029-AC5
    @Test func compact() throws {
        let older = ChatMessage(role: .user, content: String(repeating: "old ", count: 30000))
        let latest = ChatMessage(role: .user, content: "next")
        var meter = RunMeter()
        var context = TurnContext(rules: ["keep"])
        let messages = [older, latest]
        let compact = try context.request(messages, meter: &meter)
        #expect(compact.first?.content.contains("keep") == true)
        #expect(compact.last?.id == latest.id)
        #expect(context.summary != nil)
        let bytes = try JSONEncoder().encode(context)
        var replay = try JSONDecoder().decode(TurnContext.self, from: bytes)
        #expect(try replay.request(messages, meter: &meter).map(\.content) == compact.map(\.content))
    }

    // spec: SPEC-029-AC1
    // spec: SPEC-029-AC2
    @Test func cachedReads() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let file = root.appendingPathComponent("sample")
        try Data("one".utf8).write(to: file)
        let tool = ReadFileTool(workspaceRoot: root)
        let args = ["path": JSONValue.string("sample")]
        let first = try await tool.run(arguments: args, signal: AgentSignal())
        let second = try await tool.run(arguments: args, signal: AgentSignal())
        #expect(second.cached && second.content == first.content)
        try Data("two".utf8).write(to: file)
        let changed = try await tool.run(arguments: args, signal: AgentSignal())
        #expect(!changed.cached && changed.fact?.hash != first.fact?.hash)
    }
}
