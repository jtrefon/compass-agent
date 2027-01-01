@testable import CompassAgent
import Foundation
import Testing

@MainActor
final class LiveProbe: LiveAudio {
    var events: [@MainActor (LiveEvent) -> Void] = []
    var pending: AsyncStream<Void>.Continuation?
    var spoken: [String] = []
    var speaking = false
    var fail = false

    func capture(processed: Bool, update: @escaping @MainActor (LiveEvent) -> Void) async throws {
        if fail { throw VoiceFailure.device }
        let pair = AsyncStream<Void>.makeStream()
        pending = pair.continuation
        events.append(update)
        for await _ in pair.stream {}
    }

    func listen(_: @escaping @MainActor (String, Bool) -> Void) async throws {}
    func finish() { pending?.finish() }
    func speak(_ phrase: String) {
        spoken.append(phrase)
        speaking = true
    }

    func silence() { speaking = false }
}

@MainActor
struct LiveConversationTests {
    private let audio = LiveProbe()

    // spec: SPEC-046-AC1
    // spec: SPEC-046-AC2
    // spec: SPEC-048-AC1
    @Test func automaticTurn() async {
        var sent: [String] = []
        let live = LiveConversation(audio: audio, qualified: true)
        live.start(send: { sent.append($0) }, interrupt: {})
        #expect(await waitMain { audio.events.count == 1 })
        audio.events[0](.level(0.7))
        #expect(live.level == 0.7)
        audio.events[0](.activity(true))
        audio.events[0](.words("hel", false))
        #expect(live.caption == "hel")
        audio.events[0](.words("hello", true))
        audio.events[0](.activity(false))
        #expect(await waitMain { live.phase == .thinking })
        #expect(sent == ["hello"])
        live.tool()
        #expect(live.phase == .tool)
        live.play("Welcome.")
        #expect(live.phase == .speaking)
        live.completed()
        audio.speaking = false
        #expect(await waitMain { live.phase == .listening })
        live.exit()
    }

    // spec: SPEC-046-AC3
    // spec: SPEC-048-AC3
    @Test func visualApproval() async {
        let live = LiveConversation(audio: audio, qualified: false)
        live.start(send: { _ in Issue.record("unexpected send") }, interrupt: {})
        #expect(await waitMain { !audio.events.isEmpty })
        live.pause()
        audio.events[0](.words("approve", true))
        #expect(live.phase == .approval)
        #expect(live.caption.isEmpty)
        live.exit()
        audio.events[0](.words("late", true))
        #expect(live.phase == .off)
        #expect(live.caption.isEmpty)
    }

    // spec: SPEC-047-AC1
    // spec: SPEC-047-AC2
    @Test func bargeIn() async {
        var stops = 0
        var sent: [String] = []
        let live = LiveConversation(audio: audio, qualified: true)
        live.start(send: { sent.append($0) }, interrupt: { stops += 1 })
        #expect(await waitMain { !audio.events.isEmpty })
        audio.events[0](.words("hello", true))
        live.finish()
        #expect(await waitMain { live.phase == .thinking })
        live.play("The weather is sunny.")
        #expect(await waitMain { audio.events.count == 2 })
        let receive = audio.events[1]
        receive(.activity(true))
        receive(.words("weather is sunny", true))
        #expect(stops == 0)
        receive(.words("change topic", false))
        #expect(stops == 1)
        #expect(!audio.speaking)
        receive(.words("change topic please", true))
        live.completed()
        live.finish()
        #expect(await waitMain { sent.count == 2 })
        #expect(sent.last == "change topic please")
        live.exit()
    }

    // spec: SPEC-047-AC3
    @Test func fallback() async {
        audio.fail = true
        var sent: [String] = []
        let live = LiveConversation(audio: audio, qualified: true)
        live.start(send: { sent.append($0) }, interrupt: {})
        #expect(await waitMain { live.phase == .paused })
        #expect(!live.continuous)
        audio.fail = false
        live.talk()
        #expect(await waitMain { !audio.events.isEmpty })
        audio.events[0](.words("review me", true))
        live.finish()
        #expect(await waitMain { live.phase == .review })
        #expect(sent.isEmpty)
        live.confirm()
        live.confirm()
        #expect(sent == ["review me"])
        live.completed()
        #expect(live.phase == .paused)
        live.exit()
    }

    // spec: SPEC-048-AC2
    @Test func accessibility() {
        #expect(Set(LivePhase.allCases.map(\.label)).count == LivePhase.allCases.count)
        #expect(LiveShortcut.allCases.count > 1)
        #expect(LivePhase.listening.label == "Listening")
    }
}

struct LiveQualificationTests {
    // spec: SPEC-050-AC1
    // spec: SPEC-050-AC2
    // spec: SPEC-050-AC3
    @Test func gates() {
        let good = LiveSample(activation: 100, partial: 200, endpoint: 300, response: 1400, interruption: 100)
        let samples = Array(repeating: good, count: 20)
        var evidence = LiveQualification(
            builtIn: samples, headset: samples, permission: true, echo: true, adversarial: true,
            textGates: true, unintendedApprovals: 0, egress: 0, persisted: 0
        )
        #expect(evidence.passed)
        for key in [\LiveSample.activation, \.partial, \.endpoint, \.response, \.interruption] {
            evidence.builtIn = samples
            evidence.builtIn[0][keyPath: key] = 2000
            #expect(evidence.passed)
            evidence.builtIn[1][keyPath: key] = 2000
            #expect(!evidence.passed)
            evidence.builtIn[0][keyPath: key] = .nan
            #expect(!evidence.passed)
        }
        evidence.builtIn = samples
        evidence.headset.removeLast()
        #expect(!evidence.passed)
        evidence.headset = samples
        evidence.egress = 1
        #expect(!evidence.passed)
        evidence.egress = 0
        evidence.echo = false
        #expect(!evidence.passed)
    }
}

extension LiveConversationTests {
    // spec: SPEC-046-AC3
    @Test func immediateFinish() async {
        let live = LiveConversation(audio: audio, qualified: false)
        live.start(send: { _ in Issue.record("unexpected send") }, interrupt: {})
        live.finish()
        await Task.yield()
        #expect(live.phase == .paused)
        #expect(audio.events.isEmpty)
        live.exit()
    }

    // spec: SPEC-047-AC2
    @Test func interruptionDuringCancellation() async throws {
        var sent: [String] = []
        let live = LiveConversation(audio: audio, qualified: false)
        live.start(send: { sent.append($0) }, interrupt: {})
        try #require(await waitMain { audio.events.count == 1 })
        audio.events.first?(.words("One", true))
        live.finish()
        try #require(await waitMain { live.phase == .review })
        live.confirm()
        live.talk()
        try #require(await waitMain { audio.events.count == 2 })
        audio.events.last?(.words("Two", true))
        live.finish()
        try #require(await waitMain { live.phase == .review })
        live.confirm()
        #expect(sent == ["One"])
        live.completed()
        #expect(sent == ["One", "Two"])
        live.exit()
    }
}
