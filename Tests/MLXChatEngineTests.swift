@testable import CompassAgent
import Foundation
import MLXLMCommon
import Testing

private actor FakeLoadedModel: MLXLoadedModel {
    struct Call: Sendable {
        let historyContents: [String]
        let lastContent: String
        let toolsCount: Int?
        let maxKVSize: Int?
        let prefillStepSize: Int?
    }

    private(set) var calls: [Call] = []
    private(set) var activeStreams = 0
    private(set) var maxActiveStreams = 0
    private var events: [Generation] = []
    private var error: Error?
    private var hang: Bool

    init(events: [Generation] = [], error: Error? = nil, hang: Bool = false) {
        self.events = events
        self.error = error
        self.hang = hang
    }

    func stream(
        _ request: MLXGenerationRequest,
        signal: AgentSignal
    ) async -> AsyncThrowingStream<Generation, Error> {
        calls.append(Call(
            historyContents: request.history.map(\.content),
            lastContent: request.last.content,
            toolsCount: request.tools?.count,
            maxKVSize: request.parameters.maxKVSize,
            prefillStepSize: request.parameters.prefill.stepSize
        ))
        activeStreams += 1
        maxActiveStreams = max(maxActiveStreams, activeStreams)
        let events = self.events
        let error = self.error
        let hang = self.hang
        return AsyncThrowingStream { continuation in
            let task = Task {
                for event in events {
                    if Task.isCancelled { break }
                    continuation.yield(event)
                }
                if hang {
                    while !Task.isCancelled {
                        if await signal.isCancelled {
                            self.streamEnded()
                            continuation.finish(throwing: ModelProviderError.cancelled)
                            return
                        }
                        try? await Task.sleep(for: .milliseconds(5))
                    }
                }
                if let error {
                    self.streamEnded()
                    continuation.finish(throwing: error)
                    return
                }
                self.streamEnded()
                continuation.finish()
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    private func streamEnded() {
        activeStreams -= 1
    }
}

private actor FakeModelLoader: MLXModelLoading {
    let model: FakeLoadedModel
    let loadError: Error?
    private(set) var loadCount = 0
    private(set) var releaseCount = 0

    init(model: FakeLoadedModel, loadError: Error? = nil) {
        self.model = model
        self.loadError = loadError
    }

    func loadModel(from directory: URL, vision: Bool) async throws -> any MLXLoadedModel {
        loadCount += 1
        if let loadError { throw loadError }
        return model
    }

    func release() async {
        releaseCount += 1
    }
}

@Suite("MLXChatEngine")
struct MLXChatEngineTests {
    // spec: SPEC-039-AC5
    @Test("Only text sessions exclude vision tensors before checkpoint reads")
    func checkpointComponents() {
        let directory = URL(filePath: "/models/local")
        let loader = LiveMLXModelLoader()
        let text = loader.configuration(from: directory, vision: false)
        let image = loader.configuration(from: directory, vision: true)
        #expect(text.excludedComponents == [.vision])
        #expect(image.excludedComponents.isEmpty)
        for config in [text, image] {
            #expect(config.modelDirectory == directory)
            #expect(config.tokenizerDirectory == directory)
        }
    }

    private struct Harness {
        let engine: MLXChatEngine
        let model: FakeLoadedModel
        let loader: FakeModelLoader
    }

    private func makeEngine(
        events: [Generation] = [],
        hang: Bool = false,
        streamError: Error? = nil,
        loadError: Error? = nil
    ) -> Harness {
        let model = FakeLoadedModel(events: events, error: streamError, hang: hang)
        let loader = FakeModelLoader(model: model, loadError: loadError)
        let engine = MLXChatEngine(
            modelDirectory: URL(fileURLWithPath: "/tmp/fake-model"),
            spec: makeTinyModelSpec(),
            loader: loader
        )
        return Harness(engine: engine, model: model, loader: loader)
    }

    private func collect(_ stream: AsyncThrowingStream<ModelEvent, Error>) async -> Result<[ModelEvent], Error> {
        var events: [ModelEvent] = []
        do {
            for try await event in stream {
                events.append(event)
            }
            return .success(events)
        } catch {
            return .failure(error)
        }
    }

    // spec: SPEC-039-AC2
    @Test func switchingModalities() async throws {
        let harness = makeEngine()
        try await harness.engine.load()
        try await harness.engine.load(vision: true)
        try await harness.engine.load(vision: true)
        #expect(await harness.loader.loadCount == 2)
        #expect(await harness.loader.releaseCount == 1)
        try await harness.engine.load()
        #expect(await harness.loader.releaseCount == 2)
    }

    @Test("loads once, unloads through the loader, and reports loaded state")
    func loadAndUnload() async throws {
        let harness = makeEngine()
        #expect(await !harness.engine.isLoaded)

        try await harness.engine.load()
        try await harness.engine.load()
        #expect(await harness.engine.isLoaded)
        #expect(await harness.loader.loadCount == 1)

        await harness.engine.unload()
        #expect(await !harness.engine.isLoaded)
        #expect(await harness.loader.releaseCount == 1)
    }

    @Test("maps generation events and forwards request details")
    func mapsEventsAndForwardsRequest() async throws {
        let upstreamCall = MLXLMCommon.ToolCall(
            function: .init(name: "read", arguments: ["path": .string("a.txt")]),
            id: "call-1"
        )
        let info = GenerateCompletionInfo(
            promptTokenCount: 10,
            cachedPromptTokenCount: 2,
            generationTokenCount: 5,
            promptTime: 0.1,
            generationTime: 0.2
        )
        let harness = makeEngine(events: [
            .reasoning("plan"),
            .chunk("Hi"),
            .toolCall(upstreamCall),
            .info(info)
        ])
        try await harness.engine.load()
        let tool = ToolDefinition(
            name: "read",
            description: "Read a file",
            schema: JSONSchema(properties: ["path": .init(type: "string", description: "Path")], required: ["path"]),
            tier: .readOnly
        )
        let messages = [
            ChatMessage(role: .user, content: "first"),
            ChatMessage(role: .assistant, content: "answer"),
            ChatMessage(role: .user, content: "second")
        ]

        let result = await collect(harness.engine.stream(
            request: MLXRequest(messages: messages, tools: [tool], instructions: "SYS"),
            signal: AgentSignal()
        ))

        let events = try result.get()
        #expect(events.count == 4)
        #expect(events[0] == .reasoningDelta("plan"))
        #expect(events[1] == .textDelta("Hi"))
        if case let .toolCalls(calls) = events[2] {
            #expect(calls.count == 1)
            #expect(calls.first?.name == "read")
            #expect(calls.first?.arguments == .object(["path": .string("a.txt")]))
        } else {
            Issue.record("expected toolCalls event")
        }
        #expect(events[3] == .completed(TokenUsage(inputTokens: 12, outputTokens: 5)))

        let calls = await harness.model.calls
        #expect(calls.count == 1)
        #expect(calls[0].historyContents == ["SYS", "first", "answer"])
        #expect(calls[0].lastContent == "second")
        #expect(calls[0].toolsCount == 1)
        #expect(calls[0].maxKVSize == 4096)
        #expect(calls[0].prefillStepSize == 512)
    }

    @Test("emits an empty completion when upstream omits generation info")
    func synthesizesCompletion() async throws {
        let harness = makeEngine(events: [.chunk("only")])
        try await harness.engine.load()

        let result = await collect(harness.engine.stream(
            request: MLXRequest(messages: [ChatMessage(role: .user, content: "hi")], tools: [], instructions: nil),
            signal: AgentSignal()
        ))

        let events = try result.get()
        #expect(events == [.textDelta("only"), .completed(TokenUsage())])
    }

    @Test("rejects tool calls without executing and maps errors")
    func mapsRejectionAndErrors() async throws {
        let rejected = RejectedToolCall(
            reason: .undeclaredTool,
            format: .qwen35,
            rawText: "<tool_call>{}</tool_call>"
        )
        let rejecting = makeEngine(events: [.rejectedToolCall(rejected)])
        try await rejecting.engine.load()
        let rejectedResult = await collect(rejecting.engine.stream(
            request: MLXRequest(messages: [ChatMessage(role: .user, content: "hi")], tools: [], instructions: nil),
            signal: AgentSignal()
        ))
        guard case let .failure(error) = rejectedResult else {
            Issue.record("expected rejection")
            return
        }
        #expect(error as? ModelProviderError == .invalidToolCall("undeclared_tool"))

        let failing = makeEngine(streamError: ModelProviderError.generationFailed("upstream boom"))
        try await failing.engine.load()
        let failingResult = await collect(failing.engine.stream(
            request: MLXRequest(messages: [ChatMessage(role: .user, content: "hi")], tools: [], instructions: nil),
            signal: AgentSignal()
        ))
        guard case let .failure(failureError) = failingResult else {
            Issue.record("expected failure")
            return
        }
        #expect(failureError as? ModelProviderError == .generationFailed("upstream boom"))

        let generic = makeEngine(streamError: NSError(domain: "test", code: 1, userInfo: [NSLocalizedDescriptionKey: "raw failure"]))
        try await generic.engine.load()
        let genericResult = await collect(generic.engine.stream(
            request: MLXRequest(messages: [ChatMessage(role: .user, content: "hi")], tools: [], instructions: nil),
            signal: AgentSignal()
        ))
        guard case let .failure(genericError) = genericResult else {
            Issue.record("expected generic failure")
            return
        }
        #expect(genericError as? ModelProviderError == .generationFailed("raw failure"))

        let cancelling = makeEngine(streamError: CancellationError())
        try await cancelling.engine.load()
        let cancellingResult = await collect(cancelling.engine.stream(
            request: MLXRequest(messages: [ChatMessage(role: .user, content: "hi")], tools: [], instructions: nil),
            signal: AgentSignal()
        ))
        guard case let .failure(cancelError) = cancellingResult else {
            Issue.record("expected cancellation error")
            return
        }
        #expect(cancelError as? ModelProviderError == .cancelled)
    }

    @Test("guards missing load, empty transcript, and pre-cancelled signal")
    func guardsBeforeStreaming() async throws {
        let unloaded = makeEngine()
        let notLoaded = await collect(unloaded.engine.stream(
            request: MLXRequest(messages: [ChatMessage(role: .user, content: "hi")], tools: [], instructions: nil),
            signal: AgentSignal()
        ))
        guard case let .failure(error) = notLoaded else {
            Issue.record("expected not loaded failure")
            return
        }
        #expect(error as? ModelProviderError == .modelNotInstalled("/tmp/fake-model"))

        let harness = makeEngine(events: [.chunk("x")])
        try await harness.engine.load()

        let empty = await collect(harness.engine.stream(
            request: MLXRequest(messages: [], tools: [], instructions: nil),
            signal: AgentSignal()
        ))
        #expect(try empty.get().isEmpty)
        #expect(await harness.model.calls.isEmpty)

        let signal = AgentSignal()
        await signal.cancel()
        let cancelled = await collect(harness.engine.stream(
            request: MLXRequest(messages: [ChatMessage(role: .user, content: "hi")], tools: [], instructions: nil),
            signal: signal
        ))
        guard case let .failure(cancelError) = cancelled else {
            Issue.record("expected cancellation")
            return
        }
        #expect(cancelError as? ModelProviderError == .cancelled)
        #expect(await harness.model.calls.isEmpty)
    }

    @Test("cancelling the signal ends a hanging generation")
    func cancelsHangingGeneration() async throws {
        let harness = makeEngine(events: [.chunk("first")], hang: true)
        try await harness.engine.load()
        let signal = AgentSignal()

        let task = Task {
            await collect(harness.engine.stream(
                request: MLXRequest(messages: [ChatMessage(role: .user, content: "hi")], tools: [], instructions: nil),
                signal: signal
            ))
        }
        try? await Task.sleep(for: .milliseconds(30))
        await signal.cancel()
        let result = await task.value
        guard case let .failure(error) = result else {
            Issue.record("expected cancellation")
            return
        }
        #expect(error as? ModelProviderError == .cancelled)
    }

    @Test("propagates loader failures from load")
    func propagatesLoadError() async {
        let harness = makeEngine(loadError: ModelProviderError.generationFailed("missing weights"))
        do {
            try await harness.engine.load()
            Issue.record("expected load error")
        } catch let error as ModelProviderError {
            #expect(error == .generationFailed("missing weights"))
        } catch {
            Issue.record("unexpected error: \(error)")
        }
        #expect(await !harness.engine.isLoaded)
    }
}
