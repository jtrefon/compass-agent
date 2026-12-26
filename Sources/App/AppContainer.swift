import Foundation
import SwiftUI

/// The single composition root. No singletons, no global event bus, no static weak references.
@MainActor
final class AppContainer: ObservableObject {
    let workspaceRoot: URL
    let approval = ApprovalController()
    let conversationStore = ConversationStore()
    let modelStore: ModelStore
    let containment: PathContainment
    let registry: ToolRegistry
    let executor: ToolExecutor
    let loop: AgentLoop
    let chatViewModel: ChatViewModel

    var workspaceName: String {
        let name = workspaceRoot.lastPathComponent
        return name.isEmpty ? "Workspace" : name
    }

    init(
        workspaceRoot: URL? = nil,
        provider: any ModelProvider? = nil,
        modelStore: ModelStore = ModelStore(),
        diagnostics: Diagnostics = Diagnostics()
    ) {
        let root = (workspaceRoot ?? URL(fileURLWithPath: FileManager.default.currentDirectoryPath))
            .standardizedFileURL
            .resolvingSymlinksInPath()
        self.workspaceRoot = root
        self.modelStore = modelStore
        self.containment = PathContainment(workspaceRoot: root)

        let readTool = ReadFileTool(workspaceRoot: root)
        self.registry = ToolRegistry(tools: [readTool])
        self.executor = ToolExecutor(
            registry: registry,
            approval: approval,
            containment: containment,
            diagnostics: diagnostics
        )

        let modelProvider: any ModelProvider
        if let provider {
            modelProvider = provider
        } else {
            let governor = ResourceGovernor(probe: SystemMemoryProbe())
            let engine = MLXChatEngine(modelDirectory: modelStore.directory, spec: modelStore.spec)
            let prompt = (try? PromptCatalog.load())?.trimmingCharacters(in: .whitespacesAndNewlines)
            modelProvider = MLXModelProvider(
                engine: engine,
                governor: governor,
                modelStore: modelStore,
                instructions: (prompt?.isEmpty ?? true) ? nil : prompt
            )
        }
        self.loop = AgentLoop(provider: modelProvider, registry: registry, executor: executor, diagnostics: diagnostics)
        let chatViewModel = ChatViewModel(loop: loop)
        self.chatViewModel = chatViewModel

        Task {
            await approval.setHandler { request in
                await chatViewModel.requestApproval(request)
            }
        }
    }
}
