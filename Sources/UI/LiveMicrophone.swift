import AVFoundation
import Speech

protocol LiveRecognizer: Actor {
    func start(_ stream: AsyncStream<AnalyzerInput>) async throws
    func results(_ update: @escaping @MainActor (LiveEvent) -> Void) async throws
    func finalize() async throws
    func close() async
}

actor LocalRecognition: LiveRecognizer {
    let transcriber: SpeechTranscriber
    private let analyzer: SpeechAnalyzer
    private let locale: Locale
    private var acquired = false
    private var finished = false

    init(locale: Locale) {
        self.locale = locale
        transcriber = SpeechTranscriber(locale: locale, preset: .progressiveTranscription)
        analyzer = SpeechAnalyzer(modules: [transcriber])
    }

    func start(_ stream: AsyncStream<AnalyzerInput>) async throws {
        if await !AssetInventory.reservedLocales.contains(locale) {
            acquired = try await AssetInventory.reserve(locale: locale)
            guard acquired else { throw VoiceFailure.language }
        }
        try Task.checkCancellation()
        try await analyzer.start(inputSequence: stream)
    }

    func results(_ update: @escaping @MainActor (LiveEvent) -> Void) async throws {
        for try await part in transcriber.results {
            try Task.checkCancellation()
            await update(.words(String(part.text.characters), part.isFinal))
        }
    }

    func finalize() async throws {
        try await analyzer.finalizeAndFinishThroughEndOfInput()
        finished = true
    }

    func close() async {
        if !finished { await analyzer.cancelAndFinishNow() }
        finished = true
        if acquired {
            acquired = false
            await AssetInventory.release(reservedLocale: locale)
        }
    }
}

actor LiveMicrophone: SpeechCapture {
    typealias Frames = AsyncThrowingStream<AVReadOnlyAudioPCMBuffer, Error>
    private let frames = Frames.makeStream(bufferingPolicy: .bufferingOldest(32))
    private let inputs = AsyncStream<AnalyzerInput>.makeStream(bufferingPolicy: .bufferingOldest(64))
    private let recognizer: any LiveRecognizer
    private let converter: AnalyzerInputConverter
    private let update: @MainActor (LiveEvent) -> Void
    private let startSource: (Frames.Continuation) throws -> Void
    private let stopSource: () -> Void
    private var closing = false

    init(
        recognizer: any LiveRecognizer, converter: sending AnalyzerInputConverter,
        start: sending @escaping (Frames.Continuation) throws -> Void, stop: sending @escaping () -> Void,
        update: @escaping @MainActor (LiveEvent) -> Void
    ) {
        self.recognizer = recognizer
        self.converter = converter
        startSource = start
        stopSource = stop
        self.update = update
    }

    init(processed: Bool, access: SpeechAccess = .system, update: @escaping @MainActor (LiveEvent) -> Void) async throws {
        let local = try await LocalRecognition(locale: access.authorize())
        recognizer = local
        converter = try await AnalyzerInputConverter.converter(compatibleWith: [local.transcriber])
        self.update = update
        let engine = AVAudioEngine()
        var observer: NSObjectProtocol?
        var installed = false
        startSource = { sink in
            let node = engine.inputNode
            if processed {
                try node.setVoiceProcessingEnabled(true)
                guard node.isVoiceProcessingEnabled, !node.isVoiceProcessingBypassed else { throw VoiceFailure.device }
            }
            let format = node.outputFormat(forBus: 0)
            guard format.channelCount > 0, format.sampleRate > 0 else { throw VoiceFailure.device }
            try node.installAudioTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in
                if case .dropped = sink.yield(buffer) { sink.finish(throwing: VoiceFailure.device) }
            }
            installed = true
            observer = NotificationCenter.default.addObserver(
                forName: .AVAudioEngineConfigurationChange, object: engine, queue: nil
            ) { _ in sink.finish(throwing: VoiceFailure.device) }
            try engine.start()
        }
        stopSource = {
            if let observer { NotificationCenter.default.removeObserver(observer) }
            engine.stop()
            if installed { engine.inputNode.removeTap(onBus: 0) }
        }
    }

    func begin() async throws {
        try await recognizer.start(inputs.stream)
        try Task.checkCancellation()
        try startSource(frames.continuation)
    }

    func results(_ report: @escaping @MainActor (String, Bool) -> Void) async throws {
        try await withThrowingTaskGroup(of: Void.self) { group in
            group.addTask { try await self.forward() }
            group.addTask { [recognizer, update] in
                try await recognizer.results { event in
                    if case let .words(words, final) = event {
                        report(words, final)
                    } else {
                        update(event)
                    }
                }
            }
            do {
                while try await group.next() != nil {
                    guard closing else { throw VoiceFailure.device }
                }
            } catch {
                group.cancelAll()
                await close()
                throw error
            }
        }
    }

    private func forward() async throws {
        var activity = LiveActivity()
        for try await frame in frames.stream {
            try Task.checkCancellation()
            let buffer = AVAudioPCMBuffer(copying: frame)
            let level = Self.amplitude(buffer)
            try feed(converter.convert(buffer, at: nil))
            let duration = Double(frame.frameLength) / frame.format.sampleRate
            if let detected = activity.observe(level: level, duration: duration) {
                await update(.activity(detected))
            }
            await update(.level(level))
        }
        try Task.checkCancellation()
        try feed(converter.flush())
        inputs.continuation.finish()
        try await recognizer.finalize()
    }

    private func feed(_ batch: [AnalyzerInput]) throws {
        for input in batch {
            guard case .enqueued = inputs.continuation.yield(input) else { throw VoiceFailure.device }
        }
    }

    nonisolated static func amplitude(_ buffer: AVAudioPCMBuffer) -> Double {
        guard buffer.frameLength > 0 else { return 0 }
        var sum = 0.0
        for index in 0 ..< Int(buffer.frameLength) {
            let offset = index * buffer.stride
            let value: Double
            if let channel = buffer.floatChannelData?[0] {
                value = Double(channel[offset])
            } else if let channel = buffer.int16ChannelData?[0] {
                value = Double(channel[offset]) / 32768
            } else {
                return 0
            }
            sum += value * value
        }
        return min(1, sqrt(sum / Double(buffer.frameLength)) * 8)
    }

    func finalize() {
        guard !closing else { return }
        closing = true
        stopSource()
        frames.continuation.finish()
    }

    func close() async {
        finalize()
        inputs.continuation.finish()
        await recognizer.close()
    }
}

struct LiveActivity {
    private var active = false
    private var elapsed = 0.0

    mutating func observe(level: Double, duration: Double) -> Bool? {
        let detected = level >= (active ? 0.035 : 0.08)
        guard detected != active else {
            elapsed = 0
            return nil
        }
        elapsed += duration
        guard elapsed >= (active ? 0.12 : 0.04) else { return nil }
        active = detected
        elapsed = 0
        return active
    }
}
