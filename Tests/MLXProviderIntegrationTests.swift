@testable import CompassAgent
import Foundation
import Testing

/// Gated real-weight smoke test. Run with:
///   COMPASS_RUN_MLX_SMOKE=1 xcodebuild test -only-testing:CompassAgentTests/MLXProviderIntegrationTests ...
/// Requires the pinned model in Application Support/Compass Agent/models (or ModelStore default dir).
@Suite("MLXProviderIntegration")
struct MLXProviderIntegrationTests {
    private static let smokeEnabled: Bool = ProcessInfo.processInfo.environment["COMPASS_RUN_MLX_SMOKE"] == "1"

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
        let stream = provider.stream(messages: messages, tools: [], signal: AgentSignal())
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
}
