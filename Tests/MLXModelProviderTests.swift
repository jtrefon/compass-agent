@testable import CompassAgent
import Foundation
import Testing

/// Deterministic engine double: no weights, no network, fully scripted.
actor ScriptedMLXEngine: MLXEngine {
    struct Script: Sendable {
        var events: [ModelEvent]
        var eventDelay: Duration = .zero
        var hangAfterEvents: Bool = false
    }

    private(set) var isLoaded = false
    private(set) var loadCount = 0
    private(set) var unloadCount = 0
    private(set) var requests: [MLXRequest] = []
    private(set) var activeStreams = 0
    private(set) var maxActiveStreams = 0
    var loadError: Error?
    private var scripts: [Script]

    init(scripts: [Script] = []) {
        self.scripts = scripts
    }

    func load() async throws {
        loadCount += 1
        if let loadError { throw loadError }
        isLoaded = true
    }

    func unload() async {
        unloadCount += 1
        isLoaded = false
    }

    func replaceScripts(_ newScripts: [Script]) {
        scripts = newScripts
    }

    func stream(request: MLXRequest, signal: AgentSignal) -> AsyncThrowingStream<ModelEvent, Error> {
        requests.append(request)
        let script = scripts.isEmpty ? Script(events: []) : scripts.removeFirst()
        activeStreams += 1
        maxActiveStreams = max(maxActiveStreams, activeStreams)
        return AsyncThrowingStream { continuation in
            let task = Task {
                for event in script.events {
                    if Task.isCancelled { break }
                    if script.eventDelay > .zero {
                        try? await Task.sleep(for: script.eventDelay)
                    }
                    continuation.yield(event)
                }
                if script.hangAfterEvents {
                    while !Task.isCancelled {
                        if await signal.isCancelled {
                            await self.streamEnded()
                            continuation.finish(throwing: ModelProviderError.cancelled)
                            return
                        }
                        try? await Task.sleep(for: .milliseconds(5))
                    }
                }
                await self.streamEnded()
                continuation.finish()
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    private func streamEnded() {
        activeStreams -= 1
    }
}

actor FakePressureMonitor: MemoryPressureMonitoring {
    private var handler: (@Sendable (MemoryPressureLevel) -> Void)?
    private(set) var started = false
    private(set) var stopCount = 0

    func start(_ handler: @escaping @Sendable (MemoryPressureLevel) -> Void) async {
        self.handler = handler
        started = true
    }

    func stop() async {
        handler = nil
        stopCount += 1
    }

    func emit(_ level: MemoryPressureLevel) {
        handler?(level)
    }
}

@Suite("MLXModelProvider")
struct MLXModelProviderTests {
    private struct Harness {
        let provider: MLXModelProvider
        let engine: ScriptedMLXEngine
        let probe: MutableProbe
        let monitor: FakePressureMonitor
        let store: ModelStore
    }

    private func makeHarness(
        scripts: [ScriptedMLXEngine.Script] = [],
        physicalBytes: Int64 = 100_000,
        rssBytes: Int64 = 0,
        instructions: String? = "SYS",
        installed: Bool = true
    ) async throws -> Harness {
        let spec = makeTinyModelSpec()
        let store: ModelStore
        if installed {
            store = try makeInstalledStore(spec: spec).store
        } else {
            let base = FileManager.default.temporaryDirectory
                .appendingPathComponent("compass-agent-store-\(UUID().uuidString)", isDirectory: true)
            store = ModelStore(spec: spec, baseDirectory: base, downloader: NoopModelFileDownloader())
        }
        let probe = MutableProbe(physicalBytes: physicalBytes, rssBytes: rssBytes)
        let governor = ResourceGovernor(
            probe: probe,
            budget: ResourceBudget(modelLoadFraction: 0.5, kvHeadroomBytes: 1000, rssCeilingFraction: 0.75)
        )
        let engine = ScriptedMLXEngine(scripts: scripts)
        let monitor = FakePressureMonitor()
        let provider = MLXModelProvider(
            engine: engine,
            governor: governor,
            modelStore: store,
            instructions: instructions,
            memoryPressure: monitor
        )
        return Harness(provider: provider, engine: engine, probe: probe, monitor: monitor, store: store)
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

    private func sampleRequest() -> (messages: [ChatMessage], tools: [ToolDefinition]) {
        let messages = [ChatMessage(role: .user, content: "hello")]
        let tools = [
            ToolDefinition(
                name: "read",
                description: "Read a file",
                schema: JSONSchema(
                    properties: ["path": .init(type: "string", description: "Relative path")],
                    required: ["path"]
                ),
                tier: .readOnly
            )
        ]
        return (messages, tools)
    }

    // spec: SPEC-005-AC1
    @Test("loads the model once and reuses the container across turns")
    func loadsOnceAndReuses() async throws {
        let harness = try await makeHarness(scripts: [
            .init(events: [.textDelta("one"), .completed(TokenUsage(inputTokens: 1, outputTokens: 1))]),
            .init(events: [.textDelta("two"), .completed(TokenUsage(inputTokens: 2, outputTokens: 1))])
        ])
        let (messages, tools) = sampleRequest()

        let first = await collect(harness.provider.stream(messages: messages, tools: tools, signal: AgentSignal()))
        let second = await collect(harness.provider.stream(messages: messages, tools: tools, signal: AgentSignal()))

        #expect(try first.get().first == .textDelta("one"))
        #expect(try second.get().first == .textDelta("two"))
        let loadCount = await harness.engine.loadCount
        #expect(loadCount == 1)
        let requests = await harness.engine.requests
        #expect(requests.count == 2)
        #expect(requests[0].messages == messages)
        #expect(requests[0].tools == tools)
        #expect(requests[0].instructions == "SYS")
    }

    // spec: SPEC-005-AC1
    @Test("refuses to stream when the model is not installed")
    func refusesMissingModel() async throws {
        let harness = try await makeHarness(installed: false)
        let (messages, tools) = sampleRequest()

        let result = await collect(harness.provider.stream(messages: messages, tools: tools, signal: AgentSignal()))

        guard case let .failure(error) = result else {
            Issue.record("expected modelNotInstalled")
            return
        }
        guard case ModelProviderError.modelNotInstalled = error else {
            Issue.record("unexpected error: \(error)")
            return
        }
        let loadCount = await harness.engine.loadCount
        #expect(loadCount == 0)
    }

    // spec: SPEC-030-AC1
    @Test("refuses to load when the governor rejects headroom")
    func governorRefusesHeadroom() async throws {
        let harness = try await makeHarness(physicalBytes: 1000)
        let (messages, tools) = sampleRequest()

        let result = await collect(harness.provider.stream(messages: messages, tools: tools, signal: AgentSignal()))

        guard case let .failure(error) = result, let resourceError = error as? ResourceError else {
            Issue.record("expected ResourceError.insufficientHeadroom, got \(result)")
            return
        }
        #expect(resourceError == .insufficientHeadroom(requestedBytes: 1064, budgetBytes: 500))
        let loadCount = await harness.engine.loadCount
        #expect(loadCount == 0)
    }

    // spec: SPEC-005-AC2
    @Test("forwards text, reasoning, tool call, and completion events in order")
    func forwardsAllEventKinds() async throws {
        let toolCall = ToolCall(id: "call-1", name: "read", arguments: .object(["path": .string("a.txt")]))
        let expected: [ModelEvent] = [
            .reasoningDelta("thinking"),
            .textDelta("Hi"),
            .toolCalls([toolCall]),
            .completed(TokenUsage(inputTokens: 10, outputTokens: 5))
        ]
        let harness = try await makeHarness(scripts: [.init(events: expected)])
        let (messages, tools) = sampleRequest()

        let result = await collect(harness.provider.stream(messages: messages, tools: tools, signal: AgentSignal()))

        #expect(try result.get() == expected)
    }

    // spec: SPEC-005-AC3
    @Test("cancellation ends the stream but keeps the model loaded")
    func cancellationKeepsModelLoaded() async throws {
        let harness = try await makeHarness(scripts: [
            .init(events: [.textDelta("a")], hangAfterEvents: true),
            .init(events: [.textDelta("b")])
        ])
        let (messages, tools) = sampleRequest()
        let signal = AgentSignal()

        let hanging = Task { await collect(harness.provider.stream(messages: messages, tools: tools, signal: signal)) }
        #expect(await waitUntil { await harness.engine.requests.count == 1 })
        try? await Task.sleep(for: .milliseconds(20))
        await signal.cancel()
        let cancelledResult = await hanging.value

        guard case let .failure(error) = cancelledResult else {
            Issue.record("expected cancellation error")
            return
        }
        #expect((error as? ModelProviderError) == .cancelled)
        let loadedAfterCancel = await harness.engine.isLoaded
        #expect(loadedAfterCancel)

        let second = await collect(harness.provider.stream(messages: messages, tools: tools, signal: AgentSignal()))
        #expect(try second.get().first == .textDelta("b"))
        let loadCount = await harness.engine.loadCount
        #expect(loadCount == 1)
    }

    // spec: SPEC-005-AC4
    @Test("memory pressure unloads the model and the next request reloads")
    func memoryPressureUnloadsAndReloads() async throws {
        let harness = try await makeHarness(scripts: [
            .init(events: [.textDelta("first")]),
            .init(events: [.textDelta("second")])
        ])
        let (messages, tools) = sampleRequest()

        let first = await collect(harness.provider.stream(messages: messages, tools: tools, signal: AgentSignal()))
        #expect(try first.get().first == .textDelta("first"))
        let monitorStarted = await harness.monitor.started
        #expect(monitorStarted)

        await harness.monitor.emit(.warning)
        #expect(await waitUntil { await harness.engine.unloadCount == 1 })
        let loadedAfterPressure = await harness.engine.isLoaded
        #expect(!loadedAfterPressure)

        let second = await collect(harness.provider.stream(messages: messages, tools: tools, signal: AgentSignal()))
        #expect(try second.get().first == .textDelta("second"))
        let loadCount = await harness.engine.loadCount
        #expect(loadCount == 2)
        let requests = await harness.engine.requests
        #expect(requests.last?.messages == messages)
    }

    // spec: SPEC-030-AC3
    @Test("aborts generation when RSS crosses the ceiling")
    func rssCeilingAbortsStream() async throws {
        let harness = try await makeHarness(
            scripts: [.init(events: [.textDelta("a"), .textDelta("b")], eventDelay: .milliseconds(60))],
            physicalBytes: 16_000_000
        )
        let (messages, tools) = sampleRequest()

        let task = Task { await collect(harness.provider.stream(messages: messages, tools: tools, signal: AgentSignal())) }
        try? await Task.sleep(for: .milliseconds(20))
        harness.probe.setRSS(13_000_000)
        let result = await task.value

        guard case let .failure(error) = result, let resourceError = error as? ResourceError else {
            Issue.record("expected rssCeilingExceeded, got \(result)")
            return
        }
        #expect(resourceError == .rssCeilingExceeded(rssBytes: 13_000_000, ceilingBytes: 12_000_000))
    }

    // spec: SPEC-030-AC4
    @Test("concurrent stream requests execute one at a time")
    func concurrentStreamsSerialize() async throws {
        let harness = try await makeHarness(scripts: [
            .init(events: [.textDelta("first")], hangAfterEvents: true),
            .init(events: [.textDelta("second")], hangAfterEvents: true)
        ])
        let (messages, tools) = sampleRequest()
        let signal1 = AgentSignal()
        let signal2 = AgentSignal()

        let first = Task { await collect(harness.provider.stream(messages: messages, tools: tools, signal: signal1)) }
        #expect(await waitUntil { await harness.engine.activeStreams == 1 })

        let second = Task { await collect(harness.provider.stream(messages: messages, tools: tools, signal: signal2)) }
        try? await Task.sleep(for: .milliseconds(40))
        #expect(await harness.engine.requests.count == 1)

        await signal1.cancel()
        _ = await first.value
        #expect(await waitUntil { await harness.engine.requests.count == 2 })
        let maxActive = await harness.engine.maxActiveStreams
        #expect(maxActive == 1)

        await signal2.cancel()
        _ = await second.value
    }

    // spec: SPEC-030-AC5
    @Test("memory pressure unload keeps caller-owned transcript and reloads with full history")
    func pressureUnloadPreservesCallerState() async throws {
        let harness = try await makeHarness(scripts: [
            .init(events: [.textDelta("ok")]),
            .init(events: [.textDelta("again")])
        ])
        let transcript = [
            ChatMessage(role: .user, content: "first"),
            ChatMessage(role: .assistant, content: "first answer"),
            ChatMessage(role: .user, content: "second")
        ]

        let first = await collect(harness.provider.stream(messages: transcript, tools: [], signal: AgentSignal()))
        #expect(try first.get().first == .textDelta("ok"))
        await harness.monitor.emit(.critical)
        #expect(await waitUntil { await harness.engine.unloadCount == 1 })

        let second = await collect(harness.provider.stream(messages: transcript, tools: [], signal: AgentSignal()))
        #expect(try second.get().first == .textDelta("again"))
        let requests = await harness.engine.requests
        #expect(requests.last?.messages == transcript)
        let loadCount = await harness.engine.loadCount
        #expect(loadCount == 2)
    }
}
