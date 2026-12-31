import Foundation
import MLX
import MLXGuidedGeneration
@preconcurrency import MLXLLM
import MLXLMCommon
@preconcurrency import MLXVLM
import Tokenizers

/// In-process MLX engine: owns the loaded model handle and streams generation events.
/// All policy (headroom, serialization, RSS, cancellation) lives in `MLXModelProvider`.
actor MLXChatEngine: MLXEngine {
    private let modelDirectory: URL
    private let settings: InferenceSettings
    private let loader: any MLXModelLoading
    private var loadedModel: any MLXLoadedModel?

    init(modelDirectory: URL, spec: ModelSpec, settings: InferenceSettings? = nil, diagnostics: Diagnostics? = nil) {
        self.init(
            modelDirectory: modelDirectory,
            spec: spec,
            settings: settings,
            loader: LiveMLXModelLoader(format: spec.toolCallFormat, diagnostics: diagnostics)
        )
    }

    init(
        modelDirectory: URL,
        spec: ModelSpec,
        settings: InferenceSettings? = nil,
        loader: any MLXModelLoading
    ) {
        self.modelDirectory = modelDirectory
        self.settings = settings ?? .default(for: spec)
        self.loader = loader
    }

    var isLoaded: Bool {
        loadedModel != nil
    }

    private var usesVision = false

    func load(vision: Bool = false) async throws {
        if isLoaded {
            if vision == usesVision { return }
            await unload()
        }
        usesVision = vision
        loadedModel = try await loader.loadModel(from: modelDirectory, vision: vision)
    }

    func unload() async {
        loadedModel = nil
        await loader.release()
    }

    func stream(request: MLXRequest, signal: AgentSignal) -> AsyncThrowingStream<ModelEvent, Error> {
        makeModelEventStream { continuation in
            await self.produce(request: request, signal: signal, continuation: continuation)
        }
    }

    private func emit(
        _ kind: MLXGenerationKind,
        to continuation: AsyncThrowingStream<ModelEvent, Error>.Continuation,
        emittedCompletion: inout Bool
    ) -> Bool {
        switch kind {
        case let .text(text):
            continuation.yield(.textDelta(text))
        case let .reasoning(text):
            continuation.yield(.reasoningDelta(text))
        case let .toolCall(call):
            continuation.yield(.toolCalls([call]))
        case let .rejected(reason):
            continuation.finish(throwing: ModelProviderError.invalidToolCall(reason))
            return false
        case let .completed(usage):
            emittedCompletion = true
            continuation.yield(.completed(usage))
        case .ignored:
            break
        }
        return true
    }

    private func produce(
        request: MLXRequest,
        signal: AgentSignal,
        continuation: AsyncThrowingStream<ModelEvent, Error>.Continuation
    ) async {
        do {
            guard let loadedModel else {
                continuation.finish(throwing: ModelProviderError.modelNotInstalled(modelDirectory.path))
                return
            }
            if await signal.isCancelled {
                continuation.finish(throwing: ModelProviderError.cancelled)
                return
            }
            let mapped = MLXMessageMapper.upstreamMessages(from: request.messages)
            guard let last = mapped.last else {
                continuation.finish()
                return
            }
            var history = Array(mapped.dropLast())
            if let instructions = request.instructions {
                history.insert(.system(instructions), at: 0)
            }
            let tools = request.tools.isEmpty ? nil : MLXMessageMapper.upstreamToolSpecs(from: request.tools)

            var emittedCompletion = false
            let generationRequest = MLXGenerationRequest(
                history: history,
                last: last,
                tools: tools,
                parameters: settings.generateParameters()
            )
            let generations = await loadedModel.stream(generationRequest, signal: signal)
            for try await generation in generations {
                let taskCancelled = Task.isCancelled
                let signalCancelled = await signal.isCancelled
                if taskCancelled || signalCancelled {
                    continuation.finish(throwing: ModelProviderError.cancelled)
                    return
                }
                let keepGoing = emit(
                    MLXGenerationMapper.map(generation),
                    to: continuation,
                    emittedCompletion: &emittedCompletion
                )
                if !keepGoing { return }
            }
            if !emittedCompletion {
                continuation.yield(.completed(TokenUsage()))
            }
            continuation.finish()
        } catch {
            continuation.finish(throwing: ModelProviderError.wrap(error))
        }
    }
}

/// Live loader: upstream `LLMModelFactory` + `swift-transformers` tokenizer bridge.
struct LiveMLXModelLoader: MLXModelLoading {
    var format: ModelToolFormat = .qwen35
    var diagnostics: Diagnostics?

    func configuration(from directory: URL, vision: Bool) -> ResolvedModelConfiguration {
        var config = ResolvedModelConfiguration(directory: directory)
        // Skip vision tensors before checkpoint I/O instead of dropping them after loading.
        if !vision { config.excludedComponents = [.vision] }
        return config
    }

    func loadModel(from directory: URL, vision: Bool = false) async throws -> any MLXLoadedModel {
        // SPEC-038: bound reusable allocations independently of the active KV cache.
        Memory.cacheLimit = min(Memory.cacheLimit, 64 * 1024 * 1024)
        // Start fresh tokenizer work before the factory constructs the model graph.
        let loader = SwiftTransformersTokenizerLoader(directory: directory)
        defer { loader.preparation.cancel() }
        if vision { try VisualInput.validateWeights(in: directory) }
        let factory: any ModelFactory = vision ? VLMModelFactory.shared : LLMModelFactory.shared
        let context = try await factory._load(
            configuration: configuration(from: directory, vision: vision),
            tokenizerLoader: loader
        )
        let container = ModelContainer(context: context)
        return LiveMLXLoadedModel(container: container, format: format, diagnostics: diagnostics)
    }

    func release() async {
        Memory.clearCache()
    }
}

/// Owns the loaded `ModelContainer`; builds a local `ChatSession` per request so no non-Sendable
/// session state crosses actor boundaries.
actor LiveMLXLoadedModel: MLXLoadedModel {
    private let session: any MLXSessionGenerating?
    private let container: ModelContainer

    private let format: ModelToolFormat
    private let diagnostics: Diagnostics?
    private var grammar = ToolGrammar()
    private var vocabulary: Task<GrammarTokenizer, Error>?

    deinit { vocabulary?.cancel() }

    init(container: ModelContainer, format: ModelToolFormat, diagnostics: Diagnostics?, session: any MLXSessionGenerating? = nil) {
        self.session = session
        self.format = format
        self.diagnostics = diagnostics
        self.container = container
    }

    func stream(_ request: MLXGenerationRequest, signal: AgentSignal) async -> AsyncThrowingStream<Generation, Error> {
        let (stream, continuation) = AsyncThrowingStream<Generation, Error>.makeStream()
        let configuration = await container.configuration
        let tokenizer = await container.tokenizer
        if request.tools != nil, vocabulary == nil { vocabulary = ToolGrammar.prepare(tokenizer) }
        var components = Self.generationComponents(configuration: configuration, tokenizer: tokenizer)
        let mask: ToolMask?
        do {
            if let tools = request.tools {
                try await ToolGrammar.check(format, actual: configuration.toolCallFormat, diagnostics: diagnostics)
                guard let prepared = try await vocabulary?.value, let eos = tokenizer.eosTokenId else {
                    throw ModelProviderError.invalidToolCall("Missing grammar vocabulary.")
                }
                let processor = try grammar.processor(tools, vocabulary: prepared, eos: eos)
                mask = processor
                components = components.appendingLogitProcessor { processor.copy() }
            } else {
                mask = nil
            }
        } catch {
            continuation.finish(throwing: ModelProviderError.invalidToolCall(error.localizedDescription))
            return stream
        }
        let generations: AsyncThrowingStream<Generation, Error>
        do {
            generations = try await events(request, components: components)
        } catch {
            continuation.finish(throwing: error)
            return stream
        }
        let task = Task {
            do {
                for try await generation in generations {
                    let taskCancelled = Task.isCancelled
                    let signalCancelled = await signal.isCancelled
                    if taskCancelled || signalCancelled {
                        continuation.finish(throwing: ModelProviderError.cancelled)
                        return
                    }
                    if mask?.failed == true { throw ModelProviderError.invalidToolCall("Grammar rejected a token.") }
                    if case let .info(info) = generation { session?.completed(info) }
                    continuation.yield(generation)
                    if vocabulary == nil { vocabulary = ToolGrammar.prepare(tokenizer) }
                }
                continuation.finish()
            } catch is CancellationError {
                continuation.finish(throwing: ModelProviderError.cancelled)
            } catch {
                continuation.finish(throwing: error)
            }
        }
        continuation.onTermination = { _ in task.cancel() }
        return stream
    }

    private func events(
        _ request: sending MLXGenerationRequest, components: GenerationComponents
    ) async throws -> AsyncThrowingStream<Generation, Error> {
        if let session { return try await session.events(request, components: components) }
        let standard = ChatSession(
            container, history: request.history, generateParameters: request.parameters,
            components: components, tools: request.tools
        )
        return standard.streamDetails(to: [request.last])
    }

    static func generationComponents(
        configuration: ModelConfiguration,
        tokenizer: any MLXLMCommon.Tokenizer
    ) -> GenerationComponents {
        var components = GenerationComponents()
        guard let reasoning = configuration.reasoningConfig,
              let budget = try? ThinkingBudgetConfiguration(
                  maximumTokenCount: InferenceSettings.reasoningBudgetTokens,
                  minimumAnswerTokenCount: InferenceSettings.minimumAnswerTokens
              )
        else {
            return components
        }
        do {
            components = try components.applyingThinkingBudget(budget, reasoning: reasoning, tokenizer: tokenizer)
        } catch {
            // This model/tokenizer has no validated hard thinking-budget transition; keep token caps only.
        }
        return components
    }
}

/// Bridges `swift-transformers`' tokenizer into the `MLXLMCommon.Tokenizer` protocol.
struct SwiftTransformersTokenizerLoader: TokenizerLoader {
    private let directory: URL
    let preparation: Task<any MLXLMCommon.Tokenizer, Error>

    init(directory: URL) {
        self.directory = directory.standardizedFileURL
        preparation = Task(priority: .userInitiated) { try await Self.prepare(directory) }
    }

    func load(from directory: URL) async throws -> any MLXLMCommon.Tokenizer {
        guard directory.standardizedFileURL.path == self.directory.path else { throw CocoaError(.fileReadInvalidFileName) }
        return try await preparation.value
    }

    private static func prepare(_ directory: URL) async throws -> any MLXLMCommon.Tokenizer {
        let upstream = try await AutoTokenizer.from(modelFolder: directory)
        let tokenizer = TokenizerBridge(upstream: upstream)
        // Validate and compile Jinja while the factory loads weights in parallel.
        _ = try tokenizer.applyChatTemplate(
            messages: [["role": "user", "content": "Hello"]],
            tools: nil,
            additionalContext: nil
        )
        return tokenizer
    }
}

private struct TokenizerBridge: MLXLMCommon.Tokenizer {
    let upstream: any Tokenizers.Tokenizer

    func encode(text: String, addSpecialTokens: Bool) -> [Int] {
        upstream.encode(text: text, addSpecialTokens: addSpecialTokens)
    }

    func decode(tokenIds: [Int], skipSpecialTokens: Bool) -> String {
        upstream.decode(tokens: tokenIds, skipSpecialTokens: skipSpecialTokens)
    }

    func convertTokenToId(_ token: String) -> Int? {
        upstream.convertTokenToId(token)
    }

    func convertIdToToken(_ id: Int) -> String? {
        upstream.convertIdToToken(id)
    }

    var bosToken: String? { upstream.bosToken }
    var eosToken: String? { upstream.eosToken }
    var unknownToken: String? { upstream.unknownToken }

    func applyChatTemplate(
        messages: [[String: any Sendable]],
        tools: [[String: any Sendable]]?,
        additionalContext: [String: any Sendable]?
    ) throws -> [Int] {
        do {
            return try upstream.applyChatTemplate(
                messages: messages,
                tools: tools,
                additionalContext: additionalContext
            )
        } catch Tokenizers.TokenizerError.missingChatTemplate {
            throw MLXLMCommon.TokenizerError.missingChatTemplate
        }
    }
}
