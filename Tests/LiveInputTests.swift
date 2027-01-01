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
                case .activity: break
                }
            }
        }
        #expect(await waitMain { level == 0.5 })
        voice.finish()
        try await task.value
        #expect(words == "Final.")
        #expect(await recognizer.received > 0)
    }
}

extension LiveInputTests {
    // spec: SPEC-046-AC2
    @Test func speechAndActivity() async throws {
        let activity = AsyncThrowingStream<Bool, Error>.makeStream()
        let speech = AsyncThrowingStream<(String, Bool), Error>.makeStream()
        activity.continuation.yield(true)
        speech.continuation.yield(("word", false))
        speech.continuation.yield(("words", true))
        activity.continuation.yield(false)
        speech.continuation.finish()
        activity.continuation.finish()
        var speaking: [Bool] = []
        var phrases: [String] = []
        try await LiveMicrophone.relay(activity: activity.stream, words: speech.stream) { event in
            if case let .activity(value) = event { speaking.append(value) }
            if case let .words(value, final) = event, final { phrases.append(value) }
        }
        #expect(speaking == [true, false])
        #expect(phrases == ["words"])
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
    private static let marker = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        .deletingLastPathComponent().appendingPathComponent(".build/run-live-speech")

    // spec: SPEC-046-AC2
    @Test(.enabled(if: FileManager.default.fileExists(atPath: marker.path)), .timeLimit(.minutes(1)))
    func localRoundTrip() async throws {
        let language = try #require(await SpeechTranscriber.supportedLocale(equivalentTo: Locale(identifier: "en-US")))
        try #require(await SpeechTranscriber.installedLocales.contains(language))
        let recognizer = LocalRecognition(locale: language)
        let converter = try await AnalyzerInputConverter.converter(compatibleWith: [recognizer.transcriber, recognizer.detector])
        let frames = AsyncStream<LiveMicrophone.Frames.Continuation>.makeStream()
        var heard = false
        let microphone = LiveMicrophone(
            recognizer: recognizer, converter: converter, start: { frames.continuation.yield($0) }, stop: {},
            update: { event in if case .activity(true) = event { heard = true } }
        )
        try await microphone.begin()
        let sink = try #require(await frames.stream.first { _ in true })
        var transcript = ""
        let results = Task {
            try await microphone.results { text, final in if final { transcript += text } }
        }
        let speaker = AVSpeechSynthesizer()
        let phrase = AVSpeechUtterance(string: "The blue bicycle is next to the garden.")
        phrase.voice = AVSpeechSynthesisVoice(language: "en-US")
        let done = AsyncStream<Void>.makeStream()
        speaker.write(phrase, toBufferCallback: Self.render(to: sink, done: done.continuation))
        for await _ in done.stream {}
        await microphone.finalize()
        try await results.value
        await microphone.close()
        #expect(heard)
        #expect(transcript.localizedCaseInsensitiveContains("blue bicycle"))
        #expect(transcript.localizedCaseInsensitiveContains("garden"))
        withExtendedLifetime(speaker) {}
    }

    private nonisolated static func render(
        to sink: LiveMicrophone.Frames.Continuation, done: AsyncStream<Void>.Continuation
    ) -> @Sendable (AVAudioBuffer) -> Void {
        { buffer in
            guard let pcm = buffer as? AVAudioPCMBuffer, pcm.frameLength > 1 else {
                done.finish()
                return
            }
            if case .dropped = sink.yield(AVReadOnlyAudioPCMBuffer(copying: pcm)) {
                sink.finish(throwing: VoiceFailure.device)
                done.finish()
            }
        }
    }
}
