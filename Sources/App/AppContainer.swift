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
    let loop: AgentLoop
    let chatViewModel: ChatViewModel

    init(workspaceRoot: URL? = nil, provider: any ModelProvider? = nil) {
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
        self.loop = AgentLoop(provider: modelProvider, registry: registry, executor: executor)
        let chatViewModel = ChatViewModel(loop: loop, signal: AgentSignal())
        self.chatViewModel = chatViewModel

        Task {
            await approval.setHandler { request in
                await chatViewModel.requestApproval(request)
            }
        }
    }
}
