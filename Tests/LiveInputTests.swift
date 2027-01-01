import AVFoundation
@testable import CompassAgent
import Foundation
import Speech
import Testing

private actor FrameRecognizer: LiveRecognizer {
    let events = AsyncThrowingStream<LiveEvent, Error>.makeStream()
    private var reader: Task<Int, Never>?
    private(set) var received = 0

    func start(_ stream: AsyncStream<AnalyzerInput>) {
        reader = Task {
            var count = 0
            for await _ in stream { count += 1 }
            return count
        }
    }

    func results(_ update: @escaping @MainActor (LiveEvent) -> Void) async throws {
        for try await event in events.stream { await update(event) }
    }

    func finalize() async {
        received = await reader?.value ?? 0
        events.continuation.yield(.words("Final.", true))
        events.continuation.finish()
    }

    func close() {
        reader?.cancel()
        events.continuation.finish()
    }
}

@MainActor
struct LiveInputTests {
    // spec: SPEC-047-AC3
    // spec: SPEC-046-AC2
    @Test func frameDrain() async throws {
        let format = try #require(AVAudioFormat(standardFormatWithSampleRate: 16000, channels: 1))
        let buffer = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 1024))
        #expect(LiveMicrophone.amplitude(buffer) == 0)
        buffer.frameLength = 1024
        let channel = try #require(buffer.floatChannelData?[0])
        for index in 0 ..< 1024 { channel[index] = 0.0625 }
        let frame = AVReadOnlyAudioPCMBuffer(copying: buffer)
        let recognizer = FrameRecognizer()
        let target = try #require(AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: 16000, channels: 1, interleaved: false))
        var level = 0.0
        var words = ""
        var detected = false
        let voice = NativeVoice(liveInput: { _, update in
            LiveMicrophone(
                recognizer: recognizer, converter: AnalyzerInputConverter(analyzerFormat: target),
                start: { sink in sink.yield(frame) }, stop: {}, update: update
            )
        }, speaker: nil)
        let task = Task {
            try await voice.capture(processed: false) { event in
                switch event {
                case let .level(value): level = value
                case let .words(text, _): words = text
                case let .activity(value): detected = value
                }
            }
        }
        #expect(await waitMain { level == 0.5 })
        voice.finish()
        try await task.value
        #expect(words == "Final.")
        #expect(detected)
        #expect(await recognizer.received > 0)
    }
}

extension LiveInputTests {
    // spec: SPEC-046-AC2
    @Test func speechAndActivity() {
        var activity = LiveActivity()
        #expect(activity.observe(level: 0, duration: 1) == nil)
        #expect(activity.observe(level: 0.8, duration: 0.01) == nil)
        #expect(activity.observe(level: 0, duration: 0.1) == nil)
        #expect(activity.observe(level: 0.8, duration: 0.05) == true)
        #expect(activity.observe(level: 0.7, duration: 0.15) == nil)
        #expect(activity.observe(level: 0, duration: 0.05) == nil)
        #expect(activity.observe(level: 0.6, duration: 0.05) == nil)
        #expect(activity.observe(level: 0, duration: 0.14) == false)
        #expect(activity.observe(level: 0, duration: 1) == nil)
    }

    // spec: SPEC-047-AC3
    @Test func lostLiveRoute() async throws {
        let recognizer = FrameRecognizer()
        let format = try #require(AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: 16000, channels: 1, interleaved: false))
        let device = LiveMicrophone(
            recognizer: recognizer, converter: AnalyzerInputConverter(analyzerFormat: format),
            start: { $0.finish(throwing: VoiceFailure.device) }, stop: {}, update: { _ in }
        )
        try await device.begin()
        await #expect(throws: VoiceFailure.device) {
            try await device.results { _, _ in Issue.record("unexpected result on route failure") }
        }
        await device.close()
    }
}

extension LiveInputTests {
    private nonisolated static let marker = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        .deletingLastPathComponent().appendingPathComponent(".build/run-live-speech")

    // spec: SPEC-046-AC2
    @Test(.enabled(if: FileManager.default.fileExists(atPath: marker.path)), .timeLimit(.minutes(1)))
    func localRoundTrip() async throws {
        let language = try #require(await SpeechTranscriber.supportedLocale(equivalentTo: Locale(identifier: "en-US")))
        try #require(await SpeechTranscriber.installedLocales.contains(language))
        let reserved = await AssetInventory.reservedLocales.contains(language)
        let recognizer = LocalRecognition(locale: language)
        let converter = try await AnalyzerInputConverter.converter(compatibleWith: [recognizer.transcriber])
        let frames = AsyncStream<LiveMicrophone.Frames.Continuation>.makeStream()
        var transitions: [Bool] = []
        let microphone = LiveMicrophone(
            recognizer: recognizer, converter: converter, start: { frames.continuation.yield($0) }, stop: {},
            update: { event in if case let .activity(value) = event { transitions.append(value) } }
        )
        try await microphone.begin()
        #expect(await AssetInventory.reservedLocales.contains(language))
        var iterator = frames.stream.makeAsyncIterator()
        let sink = try #require(await iterator.next())
        var transcript = ""
        let results = Task {
            try await microphone.results { text, final in if final { transcript += text } }
        }
        let speaker = AVSpeechSynthesizer()
        let phrase = AVSpeechUtterance(string: "The blue bicycle is next to the garden.")
        phrase.voice = AVSpeechSynthesisVoice(language: "en-US")
        let audio = LiveMicrophone.Frames.makeStream(bufferingPolicy: .bufferingOldest(512))
        speaker.write(phrase, toBufferCallback: Self.render(to: audio.continuation))
        var last: AVReadOnlyAudioPCMBuffer?
        for try await buffer in audio.stream {
            if last == nil { try await Self.silence(buffer, sink) }
            last = buffer
            guard case .enqueued = sink.yield(buffer) else { throw VoiceFailure.device }
            try await Task.sleep(for: .seconds(Double(buffer.frameLength) / buffer.format.sampleRate))
        }
        if let last { try await Self.silence(last, sink) }
        await microphone.finalize()
        try await results.value
        await microphone.close()
        #expect(await AssetInventory.reservedLocales.contains(language) == reserved)
        #expect(transitions.first == true)
        #expect(transitions.last == false)
        #expect(transcript.localizedCaseInsensitiveContains("blue bicycle"))
        #expect(transcript.localizedCaseInsensitiveContains("garden"))
        withExtendedLifetime(speaker) {}
    }

    private static func silence(_ sample: AVReadOnlyAudioPCMBuffer, _ sink: LiveMicrophone.Frames.Continuation) async throws {
        let count = AVAudioFrameCount(sample.format.sampleRate / 20)
        let silence = try #require(AVAudioPCMBuffer(pcmFormat: sample.format, frameCapacity: count))
        silence.frameLength = count
        let frame = AVReadOnlyAudioPCMBuffer(copying: silence)
        for _ in 0 ..< 20 {
            guard case .enqueued = sink.yield(frame) else { throw VoiceFailure.device }
            try await Task.sleep(for: .milliseconds(50))
        }
    }

    private nonisolated static func render(
        to sink: LiveMicrophone.Frames.Continuation
    ) -> @Sendable (AVAudioBuffer) -> Void {
        { buffer in
            guard let pcm = buffer as? AVAudioPCMBuffer, pcm.frameLength > 1 else {
                sink.finish()
                return
            }
            if case .dropped = sink.yield(AVReadOnlyAudioPCMBuffer(copying: pcm)) {
                sink.finish(throwing: VoiceFailure.device)
            }
        }
    }
}

extension LiveInputTests {
    // spec: SPEC-046-AC2
    @Test func interleavedMeter() throws {
        let format = try #require(AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: 48000, channels: 2, interleaved: true))
        let buffer = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 32))
        buffer.frameLength = 32
        let channel = try #require(buffer.int16ChannelData?[0])
        for offset in 0 ..< 32 {
            channel[offset * buffer.stride] = 2048
            channel[offset * buffer.stride + 1] = 0
        }
        #expect(LiveMicrophone.amplitude(buffer) == 0.5)
        channel[0] = .max
        #expect(LiveMicrophone.amplitude(buffer) == 1)
    }

    // spec: SPEC-050-AC3
    @Test func deniedBeforeDeviceSetup() async {
        let access = SpeechAccess(permission: { false }, locale: { Issue.record("unexpected speech lookup"); return nil })
        await #expect(throws: VoiceFailure.permission) {
            _ = try await LiveMicrophone(processed: true, access: access) { _ in Issue.record("unexpected frame") }
        }
    }
}
