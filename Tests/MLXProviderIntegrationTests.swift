@testable import CompassAgent
import Foundation
import Testing

/// Gated real-weight smoke test. Run with:
///   COMPASS_RUN_MLX_SMOKE=1 xcodebuild test -only-testing:CompassAgentTests/MLXProviderIntegrationTests ...
/// Requires the pinned model in Application Support/Compass Agent/models (or ModelStore default dir).
@Suite("MLXProviderIntegration", .serialized)
struct MLXProviderIntegrationTests {
    private static let smokeEnabled: Bool = {
        if ProcessInfo.processInfo.environment["COMPASS_RUN_MLX_SMOKE"] == "1" { return true }
        let repositoryRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let marker = repositoryRoot.appendingPathComponent(".build/run-mlx-smoke")
        return FileManager.default.fileExists(atPath: marker.path)
    }()

    @Test("streams a real response from the pinned local model", .enabled(if: smokeEnabled))
    func realModelStreamsText() async throws {
        let store = ModelStore()
        let state = store.state()
        #expect(state.isInstalled, "Pinned model is not installed at \(store.directory.path)")

        let probe = SystemMemoryProbe()
        let governor = ResourceGovernor(probe: probe)
        let engine = MLXChatEngine(modelDirectory: store.directory, spec: ModelCatalog.default)
        let provider = MLXModelProvider(
            engine: engine,
            governor: governor,
            modelStore: store,
            instructions: "You are a concise assistant. Answer in one short sentence."
        )

        let messages = [ChatMessage(role: .user, content: "Reply with exactly: pong")]
        var text = ""
        var completed = false
        let stream = await provider.stream(messages: messages, tools: [], signal: AgentSignal())
        for try await event in stream {
            switch event {
            case let .textDelta(delta):
                text += delta
            case .completed:
                completed = true
            default:
                break
            }
        }
        print("[MLX-SMOKE] text=\(text)")
        #expect(completed)
        #expect(!text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
    }

    @Test("emits a real structured tool call", .enabled(if: smokeEnabled))
    func realModelEmitsToolCall() async throws {
        let store = ModelStore()
        #expect(store.state().isInstalled, "Pinned model is not installed at \(store.directory.path)")

        let probe = SystemMemoryProbe()
        let governor = ResourceGovernor(probe: probe)
        let engine = MLXChatEngine(modelDirectory: store.directory, spec: ModelCatalog.default)
        let provider = MLXModelProvider(
            engine: engine,
            governor: governor,
            modelStore: store,
            instructions: "You are a coding agent. Use tools when asked to inspect files. Never invent file contents."
        )
        let tool = ToolDefinition(
            name: "read",
            description: "Read a text file inside the workspace.",
            schema: JSONSchema(
                properties: ["path": .init(type: "string", description: "Workspace-relative path")],
                required: ["path"]
            ),
            tier: .readOnly
        )
        let messages = [ChatMessage(
            role: .user,
            content: "Call the read tool with path 'sample.txt'. Do not answer in text until you have the tool result."
        )]

        var calls: [CompassAgent.ToolCall] = []
        var text = ""
        let stream = await provider.stream(messages: messages, tools: [tool], signal: AgentSignal())
        for try await event in stream {
            switch event {
            case let .textDelta(delta):
                text += delta
            case let .toolCalls(received):
                calls.append(contentsOf: received)
            default:
                break
            }
        }
        print("[MLX-SMOKE] toolCalls=\(calls) text=\(text)")
        #expect(!calls.isEmpty, "expected a structured tool call, got text: \(text)")
        #expect(calls.first?.name == "read")
        #expect(calls.first?.arguments == .object(["path": .string("sample.txt")]))
    }
}
