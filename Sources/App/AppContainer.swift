import Foundation
import SwiftUI

/// The single composition root. No singletons, no global event bus, no static weak references.
@MainActor
final class AppContainer: ObservableObject {
    let workspaceRoot: URL
    let approval = ApprovalController()
    let diagnostics = Diagnostics()
    let conversationStore = ConversationStore()
    let containment: PathContainment
    let registry: ToolRegistry
    let executor: ToolExecutor
    let provider: any ModelProvider
    let loop: AgentLoop
    let chatViewModel: ChatViewModel

    init(workspaceRoot: URL? = nil, provider: (any ModelProvider)? = nil) {
        let root = (workspaceRoot ?? URL(fileURLWithPath: FileManager.default.currentDirectoryPath))
            .standardizedFileURL
            .resolvingSymlinksInPath()
        self.workspaceRoot = root
        self.containment = PathContainment(workspaceRoot: root)

        let readTool = ReadFileTool(workspaceRoot: root)
        self.registry = ToolRegistry(tools: [readTool])
        self.executor = ToolExecutor(
            registry: registry,
            approval: approval,
            containment: containment
        )
        let modelProvider = provider ?? MLXModelProvider()
        self.provider = modelProvider
        self.loop = AgentLoop(provider: modelProvider, registry: registry, executor: executor)
        self.chatViewModel = ChatViewModel(loop: loop, signal: AgentSignal())

        Task {
            await approval.setHandler { [weak chatViewModel] request in
                guard let chatViewModel else { return false }
                return await chatViewModel.requestApproval(request)
            }
        }
    }
}
