import AVFoundation
import Speech

@MainActor
protocol SpeechOutput {
    var isSpeaking: Bool { get }
    func speak(_ utterance: AVSpeechUtterance)
    @discardableResult func stopSpeaking(at boundary: AVSpeechBoundary) -> Bool
}

extension AVSpeechSynthesizer: SpeechOutput {}

struct SpeechAccess: Sendable {
    let permission: @Sendable () async -> Bool
    let locale: @Sendable () async -> Locale?

    static let system = SpeechAccess(permission: {
        await AVCaptureDevice.requestAccess(for: .audio)
    }, locale: {
        guard let language = await SpeechTranscriber.supportedLocale(equivalentTo: .current),
              await SpeechTranscriber.installedLocales.contains(language) else { return nil }
        return language
    })

    func authorize() async throws -> Locale {
        guard await permission() else { throw VoiceFailure.permission }
        try Task.checkCancellation()
        guard let language = await locale() else { throw VoiceFailure.language }
        return language
    }
}

protocol SpeechCapture: Actor {
    func begin() async throws
    func results(_ update: @escaping @MainActor (String, Bool) -> Void) async throws
    func finalize() async throws
    func close() async
}

@MainActor
final class NativeVoice: LiveAudio {
    typealias InputFactory = (Bool, @escaping @MainActor (LiveEvent) -> Void) async throws -> any SpeechCapture
    private let liveInput: InputFactory
    private var synthesizer: any SpeechOutput?
    private var end: AsyncStream<Void>.Continuation?
    private let makeCapture: () async throws -> any SpeechCapture

    init(
        makeCapture: @escaping () async throws -> any SpeechCapture = { try await Microphone() },
        liveInput: @escaping InputFactory = { try await LiveMicrophone(processed: $0, update: $1) },
        speaker: any SpeechOutput? = nil
    ) {
        self.liveInput = liveInput
        synthesizer = speaker
        self.makeCapture = makeCapture
    }

    func speak(_ phrase: String) {
        let utterance = AVSpeechUtterance(string: phrase)
        utterance.voice = AVSpeechSynthesisVoice(language: Locale.current.identifier(.bcp47))
        if synthesizer == nil { synthesizer = AVSpeechSynthesizer() }
        synthesizer?.speak(utterance)
    }

    func silence() {
        synthesizer?.stopSpeaking(at: .immediate)
    }

    func finish() {
        end?.finish()
        end = nil
    }

    var speaking: Bool { synthesizer?.isSpeaking ?? false }

    func capture(processed: Bool, update: @escaping @MainActor (LiveEvent) -> Void) async throws {
        try await record({ try await self.liveInput(processed, update) }, {
            update(.words($0, $1))
        })
    }

    func listen(_ update: @escaping @MainActor (String, Bool) -> Void) async throws {
        try await record(makeCapture, update)
    }

    private func record(
        _ factory: () async throws -> any SpeechCapture, _ update: @escaping @MainActor (String, Bool) -> Void
    ) async throws {
        let signal = AsyncStream<Void>.makeStream()
        end = signal.continuation
        let device = try await factory()
        do {
            try Task.checkCancellation()
            guard end != nil else {
                await device.close()
                return
            }
            try await device.begin()
            try await withThrowingTaskGroup(of: Bool.self) { group in
                group.addTask {
                    try await device.results(update)
                    return true
                }
                group.addTask {
                    for await _ in signal.stream {}
                    try Task.checkCancellation()
                    try await device.finalize()
                    return false
                }
                defer { group.cancelAll() }
                while let complete = try await group.next() {
                    if complete { break }
                }
            }
        } catch {
            await device.close()
            throw error
        }
        await device.close()
    }
}

struct AudioBridge: Sendable {
    let stream: AsyncStream<AnalyzerInput>
    private let continuation: AsyncStream<AnalyzerInput>.Continuation

    init(limit: Int = 64) {
        (stream, continuation) = AsyncStream.makeStream(bufferingPolicy: .bufferingOldest(limit))
    }

    func forward(_ source: some AsyncSequence<AnalyzerInput, any Error> & Sendable) async throws {
        defer { finish() }
        for try await input in source {
            try Task.checkCancellation()
            switch continuation.yield(input) {
            case .enqueued: continue
            case .terminated: return
            case .dropped: throw VoiceFailure.device
            @unknown default: throw VoiceFailure.device
            }
        }
        try Task.checkCancellation()
        throw VoiceFailure.device
    }

    func finish() {
        continuation.finish()
    }
}

private actor Microphone: SpeechCapture {
    private let source: CaptureInputSequenceProvider
    private let module: SpeechTranscriber
    private let analyzer: SpeechAnalyzer
    private let inputs = AudioBridge()
    private var forwarding: Task<Void, Never>?

    init() async throws {
        let locale = try await SpeechAccess.system.authorize()
        guard let device = AVCaptureDevice.default(for: .audio) else { throw VoiceFailure.device }
        module = SpeechTranscriber(locale: locale, preset: .progressiveTranscription)
        source = try await CaptureInputSequenceProvider.providerWithSession(from: device, compatibleWith: [module])
        analyzer = SpeechAnalyzer(modules: [module])
    }

    func begin() async throws {
        try await analyzer.start(inputSequence: inputs.stream)
        try Task.checkCancellation()
        start()
        guard source.captureSession.isRunning else { throw VoiceFailure.device }
        forwarding = Task {
            do {
                try await inputs.forward(source.analyzerInputs)
            } catch {
                if !Task.isCancelled { await analyzer.cancelAndFinishNow() }
            }
        }
    }

    private func start() { source.captureSession.startRunning() }

    func results(_ update: @escaping @MainActor (String, Bool) -> Void) async throws {
        for try await result in module.results {
            try Task.checkCancellation()
            await update(String(result.text.characters), result.isFinal)
        }
        if forwarding != nil { throw VoiceFailure.device }
    }

    private func stop() {
        forwarding?.cancel()
        forwarding = nil
        inputs.finish()
        source.captureSession.stopRunning()
    }

    func finalize() async throws {
        stop()
        try await analyzer.finalizeAndFinishThroughEndOfInput()
    }

    func close() async {
        stop()
        await analyzer.cancelAndFinishNow()
    }
}
