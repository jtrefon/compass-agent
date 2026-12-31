import Combine
@testable import CompassAgent
import Foundation
import Testing

private actor ScriptProvider: ModelProvider {
    enum Mode: Sendable { case rich, toolOnly, emptyTools, failure, cancelled }

    let mode: Mode

    init(mode: Mode) {
        self.mode = mode
    }

    func stream(
        messages: [ChatMessage],
        tools: [ToolDefinition],
        signal: AgentSignal
    ) -> AsyncThrowingStream<ModelEvent, Error> {
        let mode = mode
        let firstTurn = !messages.contains { $0.role == .tool }
        return AsyncThrowingStream { continuation in
            let task = Task {
                switch mode {
                case .rich, .toolOnly:
                    if firstTurn {
                        if mode == .rich { continuation.yield(.textDelta("Reading the note.")) }
                        continuation.yield(.toolCalls([
                            ToolCall(id: "call-1", name: "read", arguments: .object(["path": .string("note.txt")]))
                        ]))
                        continuation.yield(.completed(TokenUsage(inputTokens: 10, outputTokens: 5)))
                    } else {
                        continuation.yield(.textDelta("Done."))
                        continuation.yield(.completed(TokenUsage(inputTokens: 20, outputTokens: 6)))
                    }
                case .emptyTools:
                    continuation.yield(.toolCalls([]))
                    continuation.yield(.completed(TokenUsage(inputTokens: 10, outputTokens: 0)))
                case .cancelled:
                    continuation.finish(throwing: ModelProviderError.cancelled)
                    return
                case .failure:
                    continuation.yield(.textDelta("half"))
                    continuation.finish(throwing: ModelProviderError.generationFailed("boom"))
                    return
                }
                continuation.finish()
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }
}

private struct TraceProbe {
    let directory: URL

    var lines: [String] {
        let url = directory.appendingPathComponent("trace.ndjson")
        guard let data = try? String(contentsOf: url, encoding: .utf8) else { return [] }
        return data.split(separator: "\n").map(String.init).filter { !$0.isEmpty }
    }

    func events(kind: String) -> [[String: Any]] {
        lines.compactMap { line in
            guard let object = (try? JSONSerialization.jsonObject(with: Data(line.utf8))) as? [String: Any],
                  object["kind"] as? String == kind
            else { return nil }
            return object
        }
    }

    var raw: String {
        lines.joined(separator: "\n")
    }
}

@MainActor
private func makeProbe(
    mode: ScriptProvider.Mode,
    workspace: URL,
    prompt: String
) async throws -> (AppContainer, TraceProbe) {
    let diagnosticsDirectory = workspace.appendingPathComponent("diagnostics", isDirectory: true)
    try FileManager.default.createDirectory(at: diagnosticsDirectory, withIntermediateDirectories: true)
    try Data("hello\n".utf8).write(to: workspace.appendingPathComponent("note.txt"))
    let base = FileManager.default.temporaryDirectory
        .appendingPathComponent("compass-agent-trace-\(UUID().uuidString)", isDirectory: true)
    let store = ModelStore(spec: makeTinyModelSpec(), baseDirectory: base, downloader: NoopModelFileDownloader())
    let container = AppContainer(
        workspaceRoot: workspace,
        provider: ScriptProvider(mode: mode),
        modelStore: store,
        diagnostics: Diagnostics(directory: diagnosticsDirectory), historyDirectory: base.appendingPathComponent("history")
    )
    container.chatViewModel.send(prompt)
    // Observe the published completion after AgentLoop records its terminal trace.
    // A busy main actor must never let a polling deadline stand in for completion.
    let sending = container.chatViewModel.$isSending
    try #require(container.chatViewModel.isSending)
    for await active in sending.values where !active {
        break
    }
    try #require(!container.chatViewModel.isSending)
    return (container, TraceProbe(directory: diagnosticsDirectory))
}

// SPEC-032-AC1: run lifecycle events carry outcome, iterations, and tokens.
// spec: SPEC-032-AC1
@MainActor
@Test("successful and failed runs record lifecycle events", .timeLimit(.minutes(1)))
func runLifecycleEventsRecorded() async throws {
    let workspace = FileManager.default.temporaryDirectory
        .appendingPathComponent("compass-agent-trace-run-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: workspace, withIntermediateDirectories: true)

    let (_, probe) = try await makeProbe(mode: .rich, workspace: workspace, prompt: "Read note.txt")
    let runs = probe.events(kind: "run")
    #expect(!runs.isEmpty, "no run lifecycle events recorded")
    let completed = try #require(runs.first { ($0["message"] as? String)?.contains("outcome=completed") == true })
    let message = completed["message"] as? String ?? ""
    #expect(message.contains("iterations="))
    #expect(message.contains("tokens="))

    let failWorkspace = FileManager.default.temporaryDirectory
        .appendingPathComponent("compass-agent-trace-fail-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: failWorkspace, withIntermediateDirectories: true)
    let (_, failProbe) = try await makeProbe(mode: .failure, workspace: failWorkspace, prompt: "fail please")
    let failed = failProbe.events(kind: "run").contains {
        ($0["message"] as? String)?.contains("outcome=failed") == true
    }
    #expect(failed, "failed run recorded no outcome=failed event")
}

// spec: SPEC-034-AC3
@MainActor
@Test("provider cancellation is recorded separately from failure", .timeLimit(.minutes(1)))
func recordsProviderCancellation() async throws {
    let workspace = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: workspace) }
    let (_, probe) = try await makeProbe(mode: .cancelled, workspace: workspace, prompt: "stop")
    #expect(probe.events(kind: "run").contains { ($0["message"] as? String)?.contains("outcome=cancelled") == true })
}

// SPEC-032-AC2: tool events carry name, tier, approval, duration, status.
// spec: SPEC-032-AC2
@MainActor
@Test("tool events record decisions without arguments", .timeLimit(.minutes(1)))
func toolEventsRecorded() async throws {
    let workspace = FileManager.default.temporaryDirectory
        .appendingPathComponent("compass-agent-trace-tool-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: workspace, withIntermediateDirectories: true)
    let (_, probe) = try await makeProbe(mode: .rich, workspace: workspace, prompt: "Read note.txt")
    let tool = try #require(probe.events(kind: "tool").first)
    #expect(tool["toolName"] as? String == "read")
    let message = tool["message"] as? String ?? ""
    #expect(message.contains("tier="))
    #expect(message.contains("approved=true"))
    #expect(message.contains("durationMs="))
    #expect(message.contains("status=ok"))
}

// SPEC-032-AC3: generation timing events carry time-to-first-token and duration.
// spec: SPEC-032-AC3
@MainActor
@Test("generation timing events recorded", .timeLimit(.minutes(1)))
func generationTimingRecorded() async throws {
    let workspace = FileManager.default.temporaryDirectory
        .appendingPathComponent("compass-agent-trace-gen-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: workspace, withIntermediateDirectories: true)
    let (_, probe) = try await makeProbe(mode: .rich, workspace: workspace, prompt: "Read note.txt")
    let generation = try #require(probe.events(kind: "generation").first)
    let message = generation["message"] as? String ?? ""
    #expect(message.contains("ttftMs="))
    #expect(message.contains("durationMs="))
    #expect(message.contains("tokens="))
}

// SPEC-032-AC4: the trace stays content-free and local.
// spec: SPEC-032-AC4
@MainActor
@Test("trace contains no prompts paths or secrets", .timeLimit(.minutes(1)))
func traceStaysContentFree() async throws {
    let workspace = FileManager.default.temporaryDirectory
        .appendingPathComponent("compass-agent-trace-privacy-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: workspace, withIntermediateDirectories: true)
    let (_, probe) = try await makeProbe(mode: .rich, workspace: workspace, prompt: "Read note.txt SECRETPROMPT")
    #expect(!probe.raw.contains("SECRETPROMPT"), "prompt content leaked into the trace")
    #expect(!probe.raw.contains(workspace.path), "workspace path leaked into the trace")
    #expect(!probe.raw.contains("note.txt"), "tool argument leaked into the trace")
}

// spec: SPEC-032-AC3
@MainActor
@Test
func toolOnlyTiming() async throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let (_, probe) = try await makeProbe(mode: .toolOnly, workspace: root, prompt: "Read note.txt")
    let first = try #require(probe.events(kind: "generation").first?["message"] as? String)
    #expect(first.contains("ttftMs=") && !first.contains("ttftMs=-1"))
}

// spec: SPEC-032-AC3
@MainActor
@Test
func emptyToolsHaveNoFirstDelta() async throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let (_, probe) = try await makeProbe(mode: .emptyTools, workspace: root, prompt: "Read note.txt")
    let first = try #require(probe.events(kind: "generation").first?["message"] as? String)
    #expect(first.contains("ttftMs=-1 "))
}
