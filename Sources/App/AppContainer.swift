import Foundation
import SwiftUI

@MainActor
final class AppContainer: ObservableObject {
    let modelStore: ModelStore
    private let provider: any ModelProvider
    private let diagnostics: Diagnostics
    private let recentsFile: URL
    private let historyDirectory: URL
    @Published private var session: Session
    @Published private(set) var recentWorkspaces: [URL]

    var workspaceRoot: URL? { session.root }
    var workspaceName: String { workspaceRoot?.lastPathComponent ?? "Choose folder" }
    var chatViewModel: ChatViewModel { session.chat }
    var registry: ToolRegistry { session.registry }
    var executor: ToolExecutor { session.executor }
    var loop: AgentLoop { session.loop }
    var approval: ApprovalController { session.approval }

    var suggestions: [String] {
        workspaceRoot == nil ? [] : ["Summarize this workspace", "Find a likely bug", "Explain the project structure"]
    }

    init(
        workspaceRoot: URL? = nil,
        provider: any ModelProvider? = nil,
        modelStore: ModelStore = ModelStore(),
        diagnostics: Diagnostics = Diagnostics(),
        recentsFile: URL = AppSupport.directory().appendingPathComponent("recent-workspaces.json"),
        historyDirectory: URL = AppSupport.directory("conversations")
    ) {
        self.modelStore = modelStore
        self.diagnostics = diagnostics
        self.recentsFile = recentsFile
        self.historyDirectory = historyDirectory
        let paths = (try? JSONDecoder().decode([String].self, from: Data(contentsOf: recentsFile))) ?? []
        recentWorkspaces = paths.prefix(10).map { URL(fileURLWithPath: $0, isDirectory: true) }
        let engine = MLXChatEngine(modelDirectory: modelStore.directory, spec: modelStore.spec, diagnostics: diagnostics)
        self.provider = provider ?? MLXModelProvider(
            engine: engine, governor: ResourceGovernor(probe: SystemMemoryProbe()), modelStore: modelStore,
            instructions: try? PromptCatalog.load()
        )
        session = Session(
            root: workspaceRoot?.standardizedFileURL.resolvingSymlinksInPath(),
            provider: self.provider, model: modelStore.spec.id,
            diagnostics: diagnostics, historyDirectory: historyDirectory
        )
    }

    @discardableResult
    func selectWorkspace(_ url: URL) -> Bool {
        guard url.isFileURL, !chatViewModel.isSending else { return false }
        let root = url.standardizedFileURL.resolvingSymlinksInPath()
        guard Self.available(root) else { return false }
        if workspaceRoot?.path != root.path {
            chatViewModel.endLive()
            chatViewModel.voice.cancel()
            session = Session(
                root: root,
                provider: provider,
                model: modelStore.spec.id,
                diagnostics: diagnostics,
                historyDirectory: historyDirectory
            )
        }
        recentWorkspaces = [root] + recentWorkspaces.filter { $0.path != root.path }.prefix(9)
        do {
            try FileManager.default.createDirectory(at: recentsFile.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(recentWorkspaces.map(\.path)).write(to: recentsFile, options: .atomic)
        } catch {
            chatViewModel.errorMessage = "Could not save recent folders."
        }
        return true
    }

    static func available(_ root: URL) -> Bool {
        var directory: ObjCBool = false
        return root.path != "/" && !WorkspacePolicy.protected(root.path)
            && FileManager.default.fileExists(atPath: root.path, isDirectory: &directory) && directory.boolValue
    }

    @MainActor
    private struct Session {
        let root: URL?
        let registry: ToolRegistry
        let executor: ToolExecutor
        let approval: ApprovalController
        let loop: AgentLoop
        let chat: ChatViewModel

        init(root: URL?, provider: any ModelProvider, model: String, diagnostics: Diagnostics, historyDirectory: URL) {
            self.root = root
            let tools: [any Tool] = root.map {
                [ListFilesTool(workspaceRoot: $0), ReadFileTool(workspaceRoot: $0), SearchFilesTool(workspaceRoot: $0),
                 ScreenshotTool { try await ScreenSelection.capture() }]
            } ?? []
            registry = ToolRegistry(tools: tools)
            let presenter = Presenter()
            approval = ApprovalController { request in await presenter.present(request) }
            executor = ToolExecutor(
                registry: registry,
                approval: approval,
                containment: PathContainment(workspaceRoot: root ?? AppSupport.directory()),
                diagnostics: diagnostics
            )
            loop = AgentLoop(
                provider: provider,
                registry: registry,
                executor: executor,
                diagnostics: diagnostics,
                rules: root.map { ProjectRules(root: $0) }
            )
            let history = root.map { WorkspaceHistory(
                root: $0,
                model: model,
                store: ConversationStore(directory: historyDirectory),
                diagnostics: diagnostics
            ) }
            chat = ChatViewModel(loop: loop, history: history)
            presenter.chat = chat
        }
    }

    @MainActor
    private final class Presenter {
        weak var chat: ChatViewModel?

        func present(_ request: ApprovalRequest) async -> Bool {
            await chat?.requestApproval(request) ?? false
        }
    }
}
