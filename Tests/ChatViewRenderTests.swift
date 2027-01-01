import AppKit
@testable import CompassAgent
import Foundation
import SwiftUI
import Testing

private actor RichProvider: ModelProvider {
    enum Mode: Sendable {
        case rich
        case failure
        case hang
    }

    let mode: Mode

    init(mode: Mode) {
        self.mode = mode
    }

    func stream(
        messages: [ChatMessage],
        tools: [ToolDefinition],
        signal: AgentSignal
    ) -> AsyncThrowingStream<ModelEvent, Error> {
        let mode = self.mode
        let firstTurn = !messages.contains { $0.role == .tool }
        return AsyncThrowingStream { continuation in
            let task = Task {
                switch mode {
                case .rich:
                    if firstTurn {
                        continuation.yield(.reasoningDelta("Looking at the file first."))
                        continuation.yield(.textDelta("Reading the note."))
                        continuation.yield(.toolCalls([
                            ToolCall(id: "call-1", name: "read", arguments: .object(["path": .string("note.txt")]))
                        ]))
                        continuation.yield(.completed(TokenUsage(inputTokens: 10, outputTokens: 5)))
                    } else {
                        continuation.yield(.textDelta("Done — the note says **hello**."))
                        continuation.yield(.completed(TokenUsage(inputTokens: 20, outputTokens: 6)))
                    }
                case .failure:
                    continuation.yield(.textDelta("half"))
                    continuation.finish(throwing: ModelProviderError.generationFailed("boom"))
                    return
                case .hang:
                    continuation.yield(.textDelta("partial"))
                    while !Task.isCancelled {
                        if await signal.isCancelled {
                            continuation.finish(throwing: ModelProviderError.cancelled)
                            return
                        }
                        try? await Task.sleep(for: .milliseconds(5))
                    }
                }
                continuation.finish()
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }
}

@MainActor
private func render(_ view: some View, size: CGSize = CGSize(width: 900, height: 700)) -> NSImage? {
    let renderer = ImageRenderer(content: view.frame(width: size.width, height: size.height))
    renderer.scale = 1
    return renderer.nsImage
}

@MainActor
private func makeContainer(mode: RichProvider.Mode) throws -> (AppContainer, URL) {
    let workspace = FileManager.default.temporaryDirectory
        .appendingPathComponent("compass-agent-ui-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: workspace, withIntermediateDirectories: true)
    try Data("hello\n".utf8).write(to: workspace.appendingPathComponent("note.txt"))
    let base = FileManager.default.temporaryDirectory
        .appendingPathComponent("compass-agent-models-\(UUID().uuidString)", isDirectory: true)
    let store = ModelStore(spec: makeTinyModelSpec(), baseDirectory: base, downloader: NoopModelFileDownloader())
    let container = AppContainer(
        workspaceRoot: workspace,
        provider: RichProvider(mode: mode),
        modelStore: store,
        historyDirectory: base.appendingPathComponent("history")
    )
    return (container, workspace)
}

@MainActor
@Suite("ChatView rendering")
struct ChatViewRenderTests {
    @Test("renders the empty state")
    func rendersEmptyState() throws {
        let (container, _) = try makeContainer(mode: .rich)
        let image = render(ChatView().environmentObject(container))
        #expect(image != nil)
        #expect(image?.size.width == 900)
    }

    @Test("renders a full tool-calling transcript and approval card")
    func rendersTranscript() async throws {
        let (container, _) = try makeContainer(mode: .rich)
        container.chatViewModel.send("Read note.txt")
        try #require(await waitFor { !container.chatViewModel.isSending && container.chatViewModel.messages.count == 4 })
        #expect(container.chatViewModel.messages.map(\.role) == [.user, .assistant, .tool, .assistant])
        #expect(container.chatViewModel.messages[1].toolCalls.first?.name == "read")
        #expect(container.chatViewModel.messages[2].toolResult?.content.contains("hello") == true)

        let image = render(ChatView().environmentObject(container))
        #expect(image != nil)

        let approval = ApprovalCard(
            request: ApprovalRequest(toolName: "bash", tier: .shell, summary: "bash({\"command\": \"ls\"})")
        ) { _ in }
        #expect(render(approval) != nil)

        let single = MessageRow(message: container.chatViewModel.messages[2])
        #expect(render(single, size: CGSize(width: 600, height: 160)) != nil)
    }

    @Test("renders the error banner and dismisses it")
    func rendersErrorBanner() async throws {
        let (container, _) = try makeContainer(mode: .failure)
        container.chatViewModel.send("fail please")
        #expect(await waitFor { !container.chatViewModel.isSending && container.chatViewModel.errorMessage != nil })
        #expect(render(ChatView().environmentObject(container)) != nil)

        container.chatViewModel.errorMessage = nil
        #expect(render(ChatView().environmentObject(container)) != nil)
    }

    @Test("renders sending and stopped states")
    func rendersStoppedState() async throws {
        let (container, _) = try makeContainer(mode: .hang)
        container.chatViewModel.send("start")
        #expect(await waitFor {
            container.chatViewModel.isSending && container.chatViewModel.messages.last?.content == "partial"
        })
        #expect(render(ChatView().environmentObject(container)) != nil)

        container.chatViewModel.stop()
        #expect(await waitFor { !container.chatViewModel.isSending })
        #expect(container.chatViewModel.messages.last?.isIncomplete == true)
        #expect(render(ChatView().environmentObject(container)) != nil)
    }

    // spec: SPEC-007-AC1
    @Test("view observation follows the view model, not the container")
    func observationFollowsViewModel() async throws {
        let (container, _) = try makeContainer(mode: .rich)
        let oldShape = EvalCounter()
        let newShape = EvalCounter()
        let oldHost = NSHostingView(rootView: AnyView(
            OldShapeProbe(counter: oldShape).environmentObject(container)
        ))
        let newHost = NSHostingView(rootView: AnyView(
            NewShapeProbe(viewModel: container.chatViewModel, counter: newShape)
        ))
        oldHost.frame = NSRect(x: 0, y: 0, width: 400, height: 300)
        newHost.frame = NSRect(x: 0, y: 0, width: 400, height: 300)
        oldHost.layoutSubtreeIfNeeded()
        newHost.layoutSubtreeIfNeeded()

        container.chatViewModel.send("Read note.txt")
        #expect(await waitFor { container.chatViewModel.messages.count == 4 })
        for _ in 0 ..< 10 { try? await Task.sleep(for: .milliseconds(5)) }

        // A container-only view never invalidates on view-model changes — the
        // frozen-chat-view bug. Observing the view model directly does.
        #expect(oldShape.count == 1, "container-only probe re-evaluated; SwiftUI semantics changed")
        #expect(newShape.count >= 2, "view-model-observing probe did not re-evaluate on change")
    }

    @Test("summarizes tool arguments for chips")
    func summarizesArguments() {
        #expect(MessageRow.argumentSummary(.object([:])) == nil)
        #expect(MessageRow.argumentSummary(.string("x")) == nil)
        #expect(MessageRow.argumentSummary(.object([
            "path": .string("a.txt"),
            "line": .int(3),
            "flag": .bool(true),
            "ratio": .double(1.5),
            "items": .array([.int(1)])
        ])) == "flag: true, items, line: 3, path: a.txt, ratio: 1.5")
    }

    @Test("renders error, plain, and empty message variants")
    func rendersMessageVariants() {
        let errorTool = MessageRow(message: ChatMessage(
            role: .tool,
            content: "",
            toolResult: ToolResult(toolCallID: "c", toolName: "bash", content: "command failed", isError: true)
        ))
        #expect(render(errorTool, size: CGSize(width: 600, height: 160)) != nil)

        let plainAssistant = MessageRow(message: ChatMessage(role: .assistant, content: "plain answer"))
        #expect(render(plainAssistant, size: CGSize(width: 600, height: 160)) != nil)

        let emptyAssistant = MessageRow(message: ChatMessage(role: .assistant, content: ""))
        #expect(render(emptyAssistant, size: CGSize(width: 600, height: 80)) != nil)

        let toolWithoutResult = MessageRow(message: ChatMessage(role: .tool, content: "ignored"))
        #expect(render(toolWithoutResult, size: CGSize(width: 600, height: 60)) != nil)

        let chipWithoutArguments = MessageRow(message: ChatMessage(
            role: .assistant,
            content: "",
            toolCalls: [ToolCall(id: "t", name: "plan", arguments: .object([:]))]
        ))
        #expect(render(chipWithoutArguments, size: CGSize(width: 600, height: 100)) != nil)
    }
}

@MainActor
private final class EvalCounter {
    private(set) var count = 0
    func bump() { count += 1 }
}

private struct OldShapeProbe: View {
    @EnvironmentObject private var container: AppContainer
    let counter: EvalCounter

    var body: some View {
        counter.bump()
        return Text("\(container.chatViewModel.messages.count)")
    }
}

private struct NewShapeProbe: View {
    @ObservedObject var viewModel: ChatViewModel
    let counter: EvalCounter

    var body: some View {
        counter.bump()
        return Text("\(viewModel.messages.count)")
    }
}

// spec: SPEC-014-AC1
@MainActor
@Test("Choose folder state, missing folder error and recent menu render")
func workspacePickerStates() throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    let app = AppContainer(recentsFile: dir.appendingPathComponent("recent.json"))
    let picker = WorkspacePicker(container: app, choosingFolder: .constant(false))
    #expect(render(ChatView().environmentObject(app)) != nil)
    picker.select(dir)
    #expect(app.chatViewModel.errorMessage != nil)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    picker.select(dir)
    #expect(render(picker) != nil)
    #expect(app.workspaceRoot != nil)
    #expect(MarkdownImagePolicy.offlineAsset(dir).isEmpty)
}

extension ChatViewRenderTests {
    // spec: SPEC-048-AC1
    // spec: SPEC-048-AC2
    @Test func nativeLiveSurface() async throws {
        let (container, root) = try makeContainer(mode: .rich)
        defer { try? FileManager.default.removeItem(at: root) }
        let chat = container.chatViewModel
        chat.startLive()
        chat.live.pause()
        #expect(render(ChatView().environmentObject(container)) != nil)
        chat.endLive()

        let audio = LiveProbe()
        let live = LiveConversation(audio: audio, qualified: false)
        func draw(_ expected: LivePhase) {
            #expect(live.phase == expected)
            let panel = LiveVoicePanel(live: live, end: live.exit)
            #expect(render(panel, size: CGSize(width: 560, height: 130)) != nil)
        }
        live.start(send: { _ in }, interrupt: {})
        try #require(await waitMain { !audio.events.isEmpty })
        draw(.listening)
        audio.events.first?(.words("Read this.", true))
        live.finish()
        try #require(await waitMain { live.phase == .review })
        draw(.review)
        live.confirm()
        draw(.thinking)
        live.tool()
        draw(.tool)
        live.play("Done.")
        draw(.speaking)
        live.completed()
        audio.speaking = false
        try #require(await waitMain { live.phase == .paused })
        draw(.paused)
        live.pause()
        draw(.approval)
        live.exit()
    }
}
