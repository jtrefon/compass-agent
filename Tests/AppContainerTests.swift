@testable import CompassAgent
import Foundation
import Testing

actor PassiveProvider: ModelProvider {
    func stream(
        messages: [ChatMessage],
        tools: [ToolDefinition],
        signal: AgentSignal
    ) -> AsyncThrowingStream<ModelEvent, Error> {
        AsyncThrowingStream { continuation in
            continuation.yield(.textDelta("ok"))
            continuation.yield(.completed(TokenUsage()))
            continuation.finish()
        }
    }
}

@MainActor
@Suite("AppContainer")
struct AppContainerTests {
    private func makeWorkspace() throws -> URL {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("compass-agent-workspace-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        return root
    }

    private func makeStore() throws -> ModelStore {
        let base = FileManager.default.temporaryDirectory
            .appendingPathComponent("compass-agent-models-\(UUID().uuidString)", isDirectory: true)
        return ModelStore(spec: makeTinyModelSpec(), baseDirectory: base, downloader: NoopModelFileDownloader())
    }

    @Test("wires the default local MLX inference stack")
    func defaultWiring() async throws {
        let workspace = try makeWorkspace()
        let store = try makeStore()

        let container = AppContainer(workspaceRoot: workspace, modelStore: store)

        #expect(container.workspaceRoot?.path == workspace.standardizedFileURL.resolvingSymlinksInPath().path)
        #expect(container.modelStore.spec == store.spec)
        #expect(container.workspaceName == workspace.lastPathComponent)
        let definitions = await container.registry.definitions
        #expect(definitions.map(\.name) == ["list", "read", "search", "take_screenshot"])
        #expect(container.chatViewModel.messages.isEmpty)
    }

    @Test("accepts an injected provider and workspace root")
    func injectedProviderWiring() async throws {
        let workspace = try makeWorkspace()
        let store = try makeStore()
        let container = AppContainer(workspaceRoot: workspace, provider: PassiveProvider(), modelStore: store)

        #expect(container.modelStore.spec == store.spec)
        let containerResult = await container.executor.execute(
            ToolCall(id: "1", name: "read", arguments: .object(["path": .string("missing.txt")])),
            signal: AgentSignal()
        )
        #expect(containerResult.isError)
    }
}
