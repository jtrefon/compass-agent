import AVFoundation
@testable import CompassAgent
import Foundation
import Speech
import Testing

@MainActor
private final class VoiceProbe: VoiceIO {
    var updates: [@MainActor (String, Bool) -> Void] = []
    var spoken: [String] = []
    var stopped = 0
    var failure: VoiceFailure?
    var pending: CheckedContinuation<Void, Never>?

    func listen(_ update: @escaping @MainActor (String, Bool) -> Void) async throws {
        if let failure { throw failure }
        updates.append(update)
        await withCheckedContinuation { pending = $0 }
    }

    func finish() {
        pending?.resume()
        pending = nil
    }

    func speak(_ phrase: String) { spoken.append(phrase) }
    func silence() { stopped += 1 }
}

@MainActor
struct VoiceTests {
    private let probe = VoiceProbe()

    // spec: SPEC-044-AC1
    @Test func revisions() async {
        let session = VoiceSession(audio: probe)
        session.start()
        #expect(await waitMain { !probe.updates.isEmpty })
        probe.updates.first?("cat", false)
        probe.updates.first?("catch", false)
        #expect(session.caption == "catch")
        #expect(session.dictated.isEmpty)
        session.cancel()
    }

    // spec: SPEC-044-AC2
    @Test func finalWords() async {
        let session = VoiceSession(audio: probe)
        session.start()
        session.start()
        #expect(await waitMain { probe.updates.count == 1 })
        probe.updates.first?("One.", true)
        probe.updates.first?(" Two", true)
        probe.updates.first?(" transient", false)
        session.finish()
        #expect(await waitMain { !session.listening })
        #expect(session.takeDraft("Prefix") == "Prefix One. Two")
        #expect(session.takeDraft("").isEmpty)
    }

    // spec: SPEC-044-AC3
    @Test(arguments: [VoiceFailure.permission, .language, .device])
    func unavailable(failure: VoiceFailure) async {
        probe.failure = failure
        let session = VoiceSession(audio: probe)
        session.start()
        #expect(await waitMain { session.error != nil })
        #expect(!session.listening)
        #expect(session.takeDraft("keep") == "keep")
    }

    // spec: SPEC-045-AC1
    @Test func sentences() {
        let session = VoiceSession(audio: probe)
        session.enabled = true
        session.beginReply()
        var answer = ChatMessage(role: .assistant, content: "First. Sec")
        session.read(answer)
        session.read(answer)
        #expect(probe.spoken == ["First."])
        answer.content += "ond! Tail"
        session.read(answer, final: true)
        #expect(probe.spoken == ["First.", "Second!", "Tail"])
    }

    // spec: SPEC-045-AC2
    @Test func interrupt() {
        let session = VoiceSession(audio: probe)
        session.enabled = true
        session.beginReply()
        session.read(ChatMessage(role: .assistant, content: "Yes."), final: true)
        let count = probe.stopped
        session.enabled = false
        session.enabled = true
        session.read(ChatMessage(role: .assistant, content: "Late."), final: true)
        #expect(probe.stopped > count)
        #expect(probe.spoken == ["Yes."])
    }

    // spec: SPEC-045-AC3
    @Test func silent() {
        let session = VoiceSession(audio: probe)
        session.beginReply()
        session.read(ChatMessage(role: .assistant, content: "Hello"), final: true)
        #expect(probe.spoken.isEmpty)
    }

    // spec: SPEC-049-AC1
    @Test func explicitStart() async {
        let session = VoiceSession(audio: probe)
        #expect(probe.updates.isEmpty)
        session.start()
        #expect(await waitMain { session.listening && probe.pending != nil })
        session.cancel()
        #expect(probe.pending == nil)
    }

    // spec: SPEC-049-AC2
    @Test func lateEvents() async {
        let session = VoiceSession(audio: probe)
        session.start()
        #expect(await waitMain { probe.pending != nil })
        session.cancel()
        session.start()
        probe.updates.first?("Approve", true)
        #expect(session.caption.isEmpty)
        #expect(await waitMain { probe.updates.count == 2 })
        session.cancel()
        #expect(session.dictated.isEmpty)
    }

    // spec: SPEC-049-AC3
    @Test func sensitiveOutput() {
        let session = VoiceSession(audio: probe)
        session.enabled = true
        session.beginReply()
        session.read(ChatMessage(role: .tool, content: "Private"), final: true)
        session.read(ChatMessage(role: .assistant, content: "Password: hidden.", reasoning: "Private"), final: true)
        session.read(ChatMessage(role: .assistant, content: "Bearer abc"), final: true)
        #expect(probe.spoken.isEmpty)
    }
}

private actor RecordingFixture: SpeechCapture {
    let events = AsyncThrowingStream<(String, Bool), Error>.makeStream()
    private(set) var closed = false

    func begin() async throws {
        events.continuation.yield(("Partial", false))
    }

    func results(_ update: @escaping @MainActor (String, Bool) -> Void) async throws {
        for try await part in events.stream { await update(part.0, part.1) }
    }

    func finalize() async throws {
        events.continuation.yield(("Committed", true))
        events.continuation.finish()
    }

    func close() {
        closed = true
        events.continuation.finish()
    }
}

extension VoiceTests {
    // spec: SPEC-044-AC2
    @Test func nativeDrain() async {
        let fixture = RecordingFixture()
        let session = VoiceSession(audio: NativeVoice { fixture })
        session.start()
        #expect(await waitMain { session.caption == "Partial" })
        session.finish()
        #expect(await waitMain { !session.listening })
        #expect(await fixture.closed)
        #expect(session.takeDraft("") == "Committed")
    }

    // spec: SPEC-049-AC2
    @Test func nativeAbort() async {
        let fixture = RecordingFixture()
        let session = VoiceSession(audio: NativeVoice { fixture })
        session.start()
        #expect(await waitMain { session.caption == "Partial" })
        session.cancel()
        for _ in 0 ..< 100 where await !(fixture.closed) { await Task.yield() }
        #expect(await fixture.closed)
        #expect(session.dictated.isEmpty)
    }

    // spec: SPEC-044-AC3
    @Test func nativeDeviceError() async {
        let fixture = RecordingFixture()
        let session = VoiceSession(audio: NativeVoice { fixture })
        session.start()
        #expect(await waitMain { session.caption == "Partial" })
        fixture.events.continuation.finish(throwing: VoiceFailure.device)
        #expect(await waitMain { session.error != nil })
        #expect(await fixture.closed)
    }
}

@MainActor
private final class SilentSpeaker: SpeechOutput {
    var isSpeaking: Bool { !phrases.isEmpty }
    var phrases: [String] = []
    func speak(_ utterance: AVSpeechUtterance) { phrases.append(utterance.speechString) }
    func stopSpeaking(at boundary: AVSpeechBoundary) -> Bool {
        if boundary == .immediate { phrases.removeAll() }
        return true
    }
}

extension VoiceTests {
    // spec: SPEC-045-AC2
    @Test func systemOutput() {
        let speaker = SilentSpeaker()
        let audio = NativeVoice(speaker: speaker)
        audio.speak("Preview")
        #expect(audio.speaking)
        #expect(speaker.phrases == ["Preview"])
        audio.silence()
        #expect(speaker.phrases.isEmpty)
    }

    // spec: SPEC-049-AC1
    @Test func rejectedAccess() async {
        let access = SpeechAccess(permission: { false }, locale: { Issue.record("unexpected asset lookup"); return nil })
        await #expect(throws: VoiceFailure.permission) { try await access.authorize() }
    }

    // spec: SPEC-044-AC3
    @Test func installedLanguage() async throws {
        let missing = SpeechAccess(permission: { true }, locale: { nil })
        await #expect(throws: VoiceFailure.language) { try await missing.authorize() }
        let installed = SpeechAccess(permission: { true }, locale: { .current })
        #expect(try await installed.authorize() == .current)
    }
}

extension VoiceTests {
    // spec: SPEC-044-AC3
    @Test func boundedAudio() async throws {
        let format = try #require(AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: 16000, channels: 1, interleaved: true))
        let buffer = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 32))
        buffer.frameLength = 32
        let input = AnalyzerInput(buffer: buffer)
        let bridge = AudioBridge(limit: 1)
        let source = AsyncThrowingStream<AnalyzerInput, Error> { continuation in
            continuation.yield(input)
            continuation.yield(input)
            continuation.finish()
        }
        await #expect(throws: VoiceFailure.device) { try await bridge.forward(source) }
        var frames = 0
        for await _ in bridge.stream { frames += 1 }
        #expect(frames == 1)
    }

    // spec: SPEC-044-AC2
    @Test func stoppedBeforeDeviceReady() async throws {
        let fixture = RecordingFixture()
        let gate = AsyncStream<Void>.makeStream()
        let started = AsyncStream<Void>.makeStream()
        let audio = NativeVoice {
            started.continuation.finish()
            for await _ in gate.stream {}
            return fixture
        }
        let task = Task { try await audio.listen { _, _ in Issue.record("unexpected microphone input") } }
        for await _ in started.stream {}
        audio.finish()
        gate.continuation.finish()
        try await task.value
        #expect(await fixture.closed)
    }
}

extension VoiceTests {
    // spec: SPEC-049-AC2
    @Test func earlyFinish() async {
        let session = VoiceSession(audio: probe)
        session.start()
        session.finish()
        await Task.yield()
        #expect(!session.listening)
        #expect(probe.updates.isEmpty)
        session.cancel()
    }

    // spec: SPEC-044-AC3
    @Test func interruptedTranscript() async {
        let fixture = RecordingFixture()
        let session = VoiceSession(audio: NativeVoice { fixture })
        session.start()
        #expect(await waitMain { session.caption == "Partial" })
        fixture.events.continuation.yield(("Do not send", true))
        #expect(await waitMain { session.caption == "Do not send" })
        fixture.events.continuation.finish(throwing: VoiceFailure.device)
        #expect(await waitMain { session.error != nil })
        #expect(session.takeDraft("safe") == "safe")
    }
}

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

extension VoiceTests {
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
        var level = 0.0
        var words = ""
        let voice = NativeVoice(liveInput: { _, update in
            LiveMicrophone(
                recognizer: recognizer, converter: AnalyzerInputConverter(analyzerFormat: format),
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
