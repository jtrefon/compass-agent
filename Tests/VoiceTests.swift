@testable import CompassAgent
import Foundation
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
        let session = VoiceSession(io: probe)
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
        let session = VoiceSession(io: probe)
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
        let session = VoiceSession(io: probe)
        session.start()
        #expect(await waitMain { session.error != nil })
        #expect(!session.listening)
        #expect(session.takeDraft("keep") == "keep")
    }

    // spec: SPEC-045-AC1
    @Test func sentences() {
        let session = VoiceSession(io: probe)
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
        let session = VoiceSession(io: probe)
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
        let session = VoiceSession(io: probe)
        session.beginReply()
        session.read(ChatMessage(role: .assistant, content: "Hello"), final: true)
        #expect(probe.spoken.isEmpty)
    }

    // spec: SPEC-049-AC1
    @Test func explicitStart() async {
        let session = VoiceSession(io: probe)
        #expect(probe.updates.isEmpty)
        session.start()
        #expect(await waitMain { session.listening && probe.pending != nil })
        session.cancel()
        #expect(probe.pending == nil)
    }

    // spec: SPEC-049-AC2
    @Test func lateEvents() async {
        let session = VoiceSession(io: probe)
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
        let session = VoiceSession(io: probe)
        session.enabled = true
        session.beginReply()
        session.read(ChatMessage(role: .tool, content: "Private"), final: true)
        session.read(ChatMessage(role: .assistant, content: "Password: hidden.", reasoning: "Private"), final: true)
        session.read(ChatMessage(role: .assistant, content: "Bearer abc"), final: true)
        #expect(probe.spoken.isEmpty)
    }
}
