@testable import CompassAgent
import Foundation
import Testing

/// Records whether a test tool actually executed.
private actor ShellProbe {
    private(set) var ran = false
    func markRan() { ran = true }
}

private struct FakeShellTool: Tool {
    static let name = "fake_shell"
    static let description = "Test-only shell-tier tool."
    static let tier: PermissionTier = .shell
    static let timeout: Duration = .seconds(5)
    static let schema = JSONSchema(
        properties: ["command": .init(type: "string", description: "Command to record.", enumValues: ["echo", "ls"])],
        required: ["command"], additionalProperties: true
    )

    let probe: ShellProbe

    func run(arguments: [String: JSONValue], signal _: AgentSignal) async throws -> ToolResultPayload {
        await probe.markRan()
        return .success("ran")
    }
}

private struct SlowTool: Tool {
    static let name = "slow"
    static let description = "Test-only slow tool."
    static let tier: PermissionTier = .readOnly
    static let timeout: Duration = .milliseconds(20)
    static let schema = JSONSchema(properties: [:])

    func run(arguments: [String: JSONValue], signal _: AgentSignal) async throws -> ToolResultPayload {
        try await Task.sleep(for: .seconds(5))
        return .success("never")
    }
}

@Suite("ToolExecutor")
struct ToolExecutorTests {
    private struct Harness {
        let executor: ToolExecutor
        let approval: ApprovalController
    }

    private func makeHarness(extraTools: [any Tool] = []) async throws -> Harness {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("compass-agent-executor-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try Data("hello\nworld\n".utf8).write(to: root.appendingPathComponent("note.txt"))

        let tools: [any Tool] = [ReadFileTool(workspaceRoot: root)] + extraTools
        let approval = ApprovalController()
        let executor = ToolExecutor(
            registry: ToolRegistry(tools: tools),
            approval: approval,
            containment: PathContainment(workspaceRoot: root)
        )
        return Harness(executor: executor, approval: approval)
    }

    // spec: SPEC-002-AC1
    @Test("executes a valid read call")
    func executesRead() async throws {
        let harness = try await makeHarness()
        let call = ToolCall(
            id: "1",
            name: "read",
            arguments: .object(["path": .string("note.txt"), "start_line": .int(2)])
        )
        let result = await harness.executor.execute(call, signal: AgentSignal())
        #expect(!result.isError)
        #expect(result.content.contains("world"))
        #expect(result.toolCallID == "1")
        #expect(result.toolName == "read")
    }

    // spec: SPEC-002-AC2
    @Test("rejects unknown tools, missing fields, and unexpected fields")
    func rejectsInvalidCalls() async throws {
        let harness = try await makeHarness()
        let signal = AgentSignal()

        let unknown = await harness.executor.execute(
            ToolCall(id: "1", name: "rm", arguments: .object(["path": .string("note.txt")])),
            signal: signal
        )
        #expect(unknown.isError)

        let missing = await harness.executor.execute(
            ToolCall(id: "2", name: "read", arguments: .object([:])),
            signal: signal
        )
        #expect(missing.isError)

        let unexpected = await harness.executor.execute(
            ToolCall(id: "3", name: "read", arguments: .object([
                "path": .string("note.txt"),
                "bogus": .string("x")
            ])),
            signal: signal
        )
        #expect(unexpected.isError)
    }

    // spec: SPEC-002-AC3
    @Test("rejects path escapes before running the tool")
    func rejectsPathEscape() async throws {
        let harness = try await makeHarness()
        let escape = await harness.executor.execute(
            ToolCall(id: "1", name: "read", arguments: .object(["path": .string("../outside.txt")])),
            signal: AgentSignal()
        )
        #expect(escape.isError)
        #expect(escape.content.contains("escapes workspace"))
    }

    // spec: SPEC-002-AC4
    @Test("shell-tier tools are rejected without an approval handler")
    func deniesShellWithoutApproval() async throws {
        let probe = ShellProbe()
        let harness = try await makeHarness(extraTools: [FakeShellTool(probe: probe)])
        let result = await harness.executor.execute(
            ToolCall(id: "1", name: FakeShellTool.name, arguments: .object(["command": .string("ls")])),
            signal: AgentSignal()
        )
        #expect(result.isError)
        #expect(result.content.contains("Rejected by user"))
        let ran = await probe.ran
        #expect(!ran)
    }

    // spec: SPEC-002-AC4
    @Test("shell-tier tools run after explicit approval")
    func allowsShellWithApproval() async throws {
        let probe = ShellProbe()
        let harness = try await makeHarness(extraTools: [FakeShellTool(probe: probe)])
        await harness.approval.setHandler { _ in true }

        let result = await harness.executor.execute(
            ToolCall(id: "1", name: FakeShellTool.name, arguments: .object(["command": .string("ls")])),
            signal: AgentSignal()
        )
        #expect(!result.isError)
        let ran = await probe.ran
        #expect(ran)
    }

    // spec: SPEC-002-AC5
    @Test("times out tools that exceed their declared deadline")
    func timesOutSlowTool() async throws {
        let harness = try await makeHarness(extraTools: [SlowTool()])
        let result = await harness.executor.execute(
            ToolCall(id: "1", name: SlowTool.name, arguments: .object([:])),
            signal: AgentSignal()
        )
        #expect(result.isError)
        #expect(result.content.contains("timed out"))
    }

    // spec: SPEC-002-AC6
    @Test("a cancelled signal prevents tool execution")
    func cancelledSignalSkipsTool() async throws {
        let harness = try await makeHarness()
        let signal = AgentSignal()
        await signal.cancel()
        let result = await harness.executor.execute(
            ToolCall(id: "1", name: "read", arguments: .object(["path": .string("note.txt")])),
            signal: signal
        )
        #expect(result.isError)
        #expect(result.content.contains("cancelled"))
    }

    // spec: SPEC-034-AC1
    @Test("declared fields remain mandatory and typed on open schemas")
    func declaredArguments() async throws {
        let probe = ShellProbe()
        let harness = try await makeHarness(extraTools: [FakeShellTool(probe: probe)])
        await harness.approval.setHandler { _ in true }
        for value in [JSONValue.null, .int(3), .string("disallowed")] {
            let call = ToolCall(id: "open", name: "fake_shell", arguments: .object(["command": value]))
            #expect(await harness.executor.execute(call, signal: AgentSignal()).isError)
        }
        #expect(await !probe.ran)
    }

    // spec: SPEC-034-AC2
    @Test("large reads are bounded and ranges stop early")
    func boundedReads() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let file = root.appendingPathComponent("large")
        try Data(("one\n" + String(repeating: "x", count: 1_100_000)).utf8).write(to: file)
        let tool = ReadFileTool(workspaceRoot: root)
        let args = ["path": JSONValue.string("large")]
        let full = try await tool.run(arguments: args, signal: AgentSignal())
        #expect(full.isError)
        let first = try await tool.run(arguments: ["path": .string("large"), "end_line": .int(1)], signal: AgentSignal())
        #expect(first.content.hasSuffix("one"))
        let signal = AgentSignal()
        await signal.cancel()
        await #expect(throws: ToolError.self) { try await tool.run(arguments: args, signal: signal) }
    }

    // spec: SPEC-034-AC3
    @Test("cancellation during authorization prevents execution")
    func cancelledApproval() async throws {
        let probe = ShellProbe()
        let harness = try await makeHarness(extraTools: [FakeShellTool(probe: probe)])
        let signal = AgentSignal()
        await harness.approval.setHandler { _ in
            await signal.cancel()
            return true
        }
        let call = ToolCall(id: "late", name: "fake_shell", arguments: .object(["command": .string("echo")]))
        #expect(await harness.executor.execute(call, signal: signal).isError)
        #expect(await !probe.ran)
    }
}

extension ToolExecutorTests {
    // spec: SPEC-034-AC1
    @Test("numeric conversions reject unrepresentable offsets")
    func numericLimits() async throws {
        #expect(JSONValue.double(1e30).intValue == nil)
        #expect(JSONValue.double(1.5).intValue == nil)
        #expect(JSONValue.double(2).intValue == 2)
        let harness = try await makeHarness()
        for value in [JSONValue.null, .double(1e30), .bool(true)] {
            let call = ToolCall(id: "bad", name: "read", arguments: .object(["path": .string("note.txt"), "end_line": value]))
            #expect(await harness.executor.execute(call, signal: AgentSignal()).isError)
        }
    }

    // spec: SPEC-034-AC2
    @Test("nonregular paths, malformed text, scan and output limits fail safely")
    func readBoundaries() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let file = root.appendingPathComponent("input")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let reader = ReadFileTool(workspaceRoot: root)
        func fails(_ path: String, start: Int = 1) async throws -> Bool {
            let args: [String: JSONValue] = ["path": .string(path), "start_line": .int(start)]
            return try await reader.run(arguments: args, signal: AgentSignal()).isError
        }
        #expect(try await fails("."))
        #expect(try await fails("input"))
        #expect(try await fails("../invalid"))
        try Data([255]).write(to: file)
        #expect(try await fails("input"))
        #expect(try await fails("input", start: 2))
        try Data(repeating: 65, count: 65536).write(to: file)
        #expect(try await fails("input"))
        try Data(repeating: 65, count: 1_048_577).write(to: file)
        #expect(try await fails("input", start: 2))
        let invalid = try await reader.run(arguments: ["path": .string("input"), "end_line": .int(0)], signal: AgentSignal())
        #expect(invalid.isError)
        #expect(try await reader.run(arguments: [:], signal: AgentSignal()).isError)
    }
}
