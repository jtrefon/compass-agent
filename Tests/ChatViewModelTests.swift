@testable import CompassAgent
import Foundation
import Testing

private actor ControlledProvider: ModelProvider {
    enum Step: Sendable {
        case event(ModelEvent)
        case sleep(Duration)
        case waitForCancel
        case waitForGate(TestGate)
        case fail(ModelProviderError)
    }

    private var scripts: [[Step]]
    private(set) var callCount = 0

    init(scripts: [[Step]]) {
        self.scripts = scripts
    }

    func stream(
        messages: [ChatMessage],
        tools: [ToolDefinition],
        signal: AgentSignal
    ) -> AsyncThrowingStream<ModelEvent, Error> {
        callCount += 1
        let steps = scripts.isEmpty ? [] : scripts.removeFirst()
        return AsyncThrowingStream { continuation in
            let task = Task {
                for step in steps {
                    if Task.isCancelled { break }
                    switch step {
                    case let .event(event):
                        continuation.yield(event)
                    case let .sleep(duration):
                        try? await Task.sleep(for: duration)
                    case .waitForCancel:
                        while !Task.isCancelled {
                            if await signal.isCancelled {
                                continuation.finish(throwing: ModelProviderError.cancelled)
                                return
                            }
                            try? await Task.sleep(for: .milliseconds(5))
                        }
                    case let .waitForGate(gate):
                        await gate.wait()
                    case let .fail(error):
                        continuation.finish(throwing: error)
                        return
                    }
                }
                continuation.finish()
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }
}

@MainActor
func waitMain(timeout: Duration = .seconds(5), _ condition: @MainActor () -> Bool) async -> Bool {
    let deadline = ContinuousClock.now + timeout
    while ContinuousClock.now < deadline {
        if condition() { return true }
        try? await Task.sleep(for: .milliseconds(5))
    }
    return condition()
}

@MainActor
@Suite("ChatViewModel streaming")
struct ChatViewModelTests {
    private func makeViewModel(provider: ControlledProvider, audio: any LiveAudio = NativeVoice()) -> ChatViewModel {
        let registry = ToolRegistry(tools: [])
        let executor = ToolExecutor(
            registry: registry,
            approval: ApprovalController(),
            containment: PathContainment(workspaceRoot: URL(fileURLWithPath: "/tmp"))
        )
        let loop = AgentLoop(provider: provider, registry: registry, executor: executor)
        return ChatViewModel(loop: loop, audio: audio)
    }

    // spec: SPEC-007-AC1
    @Test("assistant text streams into place and commits once complete")
    func streamsTextInPlace() async {
        let gate = TestGate()
        let provider = ControlledProvider(scripts: [[
            .event(.textDelta("Hello")),
            .waitForGate(gate),
            .event(.textDelta(" world")),
            .event(.completed(TokenUsage(inputTokens: 3, outputTokens: 2)))
        ]])
        let viewModel = makeViewModel(provider: provider)

        viewModel.send("hi")

        #expect(await waitMain { viewModel.messages.count == 2 && viewModel.messages.last?.content == "Hello" })
        #expect(viewModel.isSending)
        #expect(viewModel.messages.first?.role == .user)
        #expect(viewModel.messages.first?.content == "hi")

        await gate.release()
        #expect(await waitMain { !viewModel.isSending })
        #expect(viewModel.messages.count == 2)
        #expect(viewModel.messages.last?.role == .assistant)
        #expect(viewModel.messages.last?.content == "Hello world")
        #expect(viewModel.messages.last?.isIncomplete != true)
        #expect(viewModel.errorMessage == nil)
    }

    // spec: SPEC-007-AC2
    @Test("reasoning is kept out of the committed content")
    func reasoningStaysSeparate() async {
        let provider = ControlledProvider(scripts: [[
            .event(.reasoningDelta("plan first")),
            .event(.textDelta("answer")),
            .event(.completed(TokenUsage()))
        ]])
        let viewModel = makeViewModel(provider: provider)

        viewModel.send("question")
        #expect(await waitMain { !viewModel.isSending })

        let assistant = viewModel.messages.last
        #expect(assistant?.role == .assistant)
        #expect(assistant?.content == "answer")
        #expect(assistant?.reasoning == "plan first")
        #expect(assistant?.content.contains("plan first") == false)
    }

    // spec: SPEC-007-AC3
    @Test("stop cancels, keeps partial output marked incomplete, and accepts a new message")
    func stopKeepsPartialOutput() async {
        let provider = ControlledProvider(scripts: [
            [
                .event(.textDelta("partial")),
                .waitForCancel
            ],
            [
                .event(.textDelta("second answer")),
                .event(.completed(TokenUsage()))
            ]
        ])
        let viewModel = makeViewModel(provider: provider)

        viewModel.send("first")
        #expect(await waitMain { viewModel.messages.last?.role == .assistant && viewModel.messages.last?.content == "partial" })
        #expect(viewModel.isSending)

        viewModel.stop()
        #expect(await waitMain { !viewModel.isSending })
        #expect(viewModel.messages.last?.content == "partial")
        #expect(viewModel.messages.last?.isIncomplete == true)
        #expect(viewModel.errorMessage == nil)

        viewModel.send("second")
        #expect(await waitMain { !viewModel.isSending && viewModel.messages.last?.content == "second answer" })
        #expect(viewModel.errorMessage == nil)
    }

    // spec: SPEC-007-AC4
    @Test("provider errors surface inline, drop the failed draft, and allow retry")
    func providerErrorRecoverable() async {
        let provider = ControlledProvider(scripts: [
            [
                .event(.textDelta("half")),
                .fail(.generationFailed("boom"))
            ],
            [
                .event(.textDelta("recovered")),
                .event(.completed(TokenUsage()))
            ]
        ])
        let viewModel = makeViewModel(provider: provider)

        viewModel.send("first")
        #expect(await waitMain { !viewModel.isSending })

        #expect(viewModel.errorMessage?.contains("boom") == true)
        #expect(viewModel.messages.count == 1)
        #expect(viewModel.messages.first?.role == .user)

        viewModel.send("retry")
        #expect(await waitMain { !viewModel.isSending && viewModel.messages.last?.content == "recovered" })
        #expect(viewModel.errorMessage == nil)
        #expect(viewModel.messages.count == 3)
    }

    // spec: SPEC-034-AC3
    @Test("Stop withdraws a pending approval")
    func withdrawApproval() async {
        let viewModel = makeViewModel(provider: ControlledProvider(scripts: [[.waitForCancel]]))
        viewModel.send("inspect")
        let answer = Task {
            await viewModel.requestApproval(ApprovalRequest(toolName: "shell", tier: .shell, summary: "test"))
        }
        #expect(await waitMain { viewModel.pendingApproval != nil })
        viewModel.stop()
        #expect(viewModel.pendingApproval == nil)
        viewModel.resolveApproval(false)
        #expect(await !answer.value)
        #expect(await waitMain { !viewModel.isSending })
    }
}

extension ChatViewModelTests {
    // spec: SPEC-046-AC1
    @Test func reviewedVoiceMessage() async {
        let audio = LiveProbe()
        let provider = ControlledProvider(scripts: [[
            .event(.textDelta("Answer.")),
            .event(.completed(.init(inputTokens: 2, outputTokens: 1)))
        ]])
        let chat = makeViewModel(provider: provider, audio: audio)
        chat.startLive()
        #expect(await waitMain { !audio.events.isEmpty })
        audio.events.first?(.words("Question", true))
        chat.live.finish()
        #expect(await waitMain { chat.live.phase == .review })
        #expect(chat.messages.isEmpty)
        chat.live.confirm()
        #expect(await waitMain { !chat.isSending })
        #expect(chat.messages.map(\.content) == ["Question", "Answer."])
        #expect(audio.spoken == ["Answer."])
        #expect(await provider.callCount == 1)
        chat.endLive()
        #expect(!audio.speaking)
        #expect(!chat.voice.enabled)
    }

    // spec: SPEC-048-AC3
    @Test func livePermission() async {
        let audio = LiveProbe()
        let chat = makeViewModel(provider: ControlledProvider(scripts: []), audio: audio)
        chat.startLive()
        #expect(await waitMain { !audio.events.isEmpty })
        let decision = Task { await chat.requestApproval(ApprovalRequest(toolName: "shell", tier: .shell, summary: "test")) }
        #expect(await waitMain { chat.pendingApproval != nil })
        audio.events.first?(.words("yes", true))
        #expect(chat.live.phase == .approval)
        #expect(chat.pendingApproval != nil)
        chat.resolveApproval(false)
        #expect(await !decision.value)
        #expect(chat.live.phase == .off)
    }
}

extension ChatViewModelTests {
    // spec: SPEC-046-AC2
    @Test func continuousChat() async throws {
        let audio = LiveProbe()
        let provider = ControlledProvider(scripts: [
            [.event(.textDelta("First reply.")), .event(.completed(.init(inputTokens: 2, outputTokens: 2)))],
            [.event(.textDelta("Second reply.")), .event(.completed(.init(inputTokens: 4, outputTokens: 2)))]
        ])
        let chat = ChatViewModel(loop: AppContainer(provider: provider).loop, audio: audio, liveQualified: true)
        chat.startLive()
        for question in ["One", "Two"] {
            try #require(await waitMain { chat.live.phase == .listening && audio.pending != nil })
            let before = audio.events.count
            let receive = try #require(audio.events.last)
            receive(.activity(true))
            receive(.words(question, true))
            receive(.activity(false))
            try #require(await waitMain { audio.speaking && !chat.isSending })
            audio.speaking = false
            try #require(await waitMain { chat.live.phase == .listening && audio.events.count >= before + 2 })
        }
        chat.endLive()
        #expect(chat.messages.map(\.content) == ["One", "First reply.", "Two", "Second reply."])
        #expect(audio.spoken == ["First reply.", "Second reply."])
    }
}
