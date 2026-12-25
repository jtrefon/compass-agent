import Foundation

/// Orchestrates local inference: load authorization, single-inference serialization, RSS ceiling,
/// cancellation, and memory-pressure unload — delegating the actual MLX work to an `MLXEngine`.
actor MLXModelProvider: ModelProvider {
    private let engine: any MLXEngine
    private let governor: ResourceGovernor
    private let modelStore: ModelStore
    private let instructions: String?
    private let memoryPressure: any MemoryPressureMonitoring

    private var monitoringStarted = false
    private var activeRuns = 0
    private var pendingUnload = false

    init(
        engine: any MLXEngine,
        governor: ResourceGovernor,
        modelStore: ModelStore,
        instructions: String? = nil,
        memoryPressure: any MemoryPressureMonitoring = SystemMemoryPressureMonitor()
    ) {
        self.engine = engine
        self.governor = governor
        self.modelStore = modelStore
        self.instructions = instructions
        self.memoryPressure = memoryPressure
    }

    func stream(
        messages: [ChatMessage],
        tools: [ToolDefinition],
        signal: AgentSignal
    ) -> AsyncThrowingStream<ModelEvent, Error> {
        makeModelEventStream { continuation in
            await self.produce(
                messages: messages,
                tools: tools,
                signal: signal,
                continuation: continuation
            )
        }
    }

    private func produce(
        messages: [ChatMessage],
        tools: [ToolDefinition],
        signal: AgentSignal,
        continuation: AsyncThrowingStream<ModelEvent, Error>.Continuation
    ) async {
        await startMonitoringIfNeeded()
        await governor.acquireInferenceSlot()
        activeRuns += 1

        do {
            if await signal.isCancelled { throw ModelProviderError.cancelled }
            let state = modelStore.state()
            guard state.isInstalled else {
                throw ModelProviderError.modelNotInstalled(modelStore.directory.path)
            }
            try await governor.authorizeLoad(weightsBytes: state.weightsBytes)
            if await !(engine.isLoaded) {
                try await engine.load()
            }

            let request = MLXRequest(messages: messages, tools: tools, instructions: instructions)
            let events = await engine.stream(request: request, signal: signal)
            for try await event in events {
                let taskCancelled = Task.isCancelled
                let signalCancelled = await signal.isCancelled
                if taskCancelled || signalCancelled {
                    throw ModelProviderError.cancelled
                }
                try await governor.checkRSS()
                continuation.yield(event)
            }
            continuation.finish()
        } catch let error as ResourceError {
            continuation.finish(throwing: error)
        } catch {
            continuation.finish(throwing: ModelProviderError.wrap(error))
        }

        await finishRun()
    }

    private func finishRun() async {
        activeRuns -= 1
        await governor.releaseInferenceSlot()
        if pendingUnload, activeRuns == 0 {
            pendingUnload = false
            await engine.unload()
        }
    }

    /// Stops memory-pressure monitoring; called on app teardown and in tests.
    func shutdown() async {
        await memoryPressure.stop()
        monitoringStarted = false
    }

    private func startMonitoringIfNeeded() async {
        guard !monitoringStarted else { return }
        monitoringStarted = true
        await memoryPressure.start { [weak self] _ in
            guard let self else { return }
            Task { await self.handleMemoryPressure() }
        }
    }

    private func handleMemoryPressure() async {
        if activeRuns == 0 {
            await engine.unload()
        } else {
            pendingUnload = true
        }
    }
}
