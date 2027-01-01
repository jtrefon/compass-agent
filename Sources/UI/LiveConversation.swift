import SwiftUI

enum LiveEvent: Sendable {
    case words(String, Bool)
    case activity(Bool)
    case level(Double)
}

@MainActor
protocol LiveAudio: VoiceIO {
    var speaking: Bool { get }
    func capture(processed: Bool, update: @escaping @MainActor (LiveEvent) -> Void) async throws
}

enum LivePhase: String, CaseIterable {
    case off = "End conversation"
    case listening = "Listening"
    case review = "Review transcript"
    case thinking = "Thinking"
    case speaking = "Speaking"
    case tool = "Using tools"
    case approval = "Review required"
    case paused = "Push to talk"
    var label: String { rawValue }
}

enum LiveShortcut: String, CaseIterable {
    case voice = "v"
    case live = "l"
    case talk = "t"
}

@MainActor
final class LiveConversation: ObservableObject {
    @Published private(set) var phase = LivePhase.off
    @Published private(set) var caption = ""
    @Published private(set) var level = 0.0
    @Published private(set) var continuous = false
    private let audio: any LiveAudio
    private let qualified: Bool
    private var send: ((String) -> Void)?
    private var interrupt: (() -> Void)?
    private var capture: Task<Void, Never>?
    private var endpoint: Task<Void, Never>?
    private var playback: Task<Void, Never>?
    private var epoch = 0
    private var stable = ""
    private var output = ""
    private var activeSpeech = false
    private var started = false
    private var finishing = false
    private var generating = false
    private var interrupted = false
    private var pending: String?

    init(audio: any LiveAudio, qualified: Bool) {
        self.audio = audio
        self.qualified = qualified
    }

    func start(send: @escaping (String) -> Void, interrupt: @escaping () -> Void) {
        guard phase == .off else { return }
        self.send = send
        self.interrupt = interrupt
        continuous = qualified
        listen()
    }

    func talk() {
        guard [.paused, .review, .speaking, .thinking].contains(phase) else { return }
        if generating || phase == .speaking { cutOff() }
        stopInput()
        listen()
    }

    private func listen() {
        phase = .listening
        caption = ""
        output = ""
        if capture == nil { openInput() }
    }

    private func openInput() {
        epoch += 1
        capture = Task { [weak self, audio, continuous, epoch] in
            do {
                try Task.checkCancellation()
                self?.started = true
                try await audio.capture(processed: continuous) { [weak self] event in
                    guard let self, self.epoch == epoch else { return }
                    receive(event)
                }
                guard let self, self.epoch == epoch else { return }
                guard finishing else { throw VoiceFailure.device }
                ended()
            } catch {
                guard let self, self.epoch == epoch else { return }
                if generating { cutOff() }
                pause()
                self.continuous = false
                phase = .paused
                caption = ((error as? VoiceFailure) ?? .device).guidance
            }
        }
    }

    private func receive(_ event: LiveEvent) {
        switch event {
        case let .level(value):
            level = min(1, max(0, value))
        case let .activity(active):
            activeSpeech = active
            endpoint?.cancel()
            if !active, continuous, !finishing, phase == .listening {
                endpoint = Task { [weak self] in
                    do { try await Task.sleep(for: .milliseconds(180)) } catch { return }
                    self?.finish()
                }
            }
        case let .words(words, final):
            let text = words.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { return }
            if phase == .speaking {
                guard activeSpeech, Self.distinct(text, from: output) else { return }
                cutOff()
                phase = .listening
            }
            guard phase == .listening else { return }
            caption = [stable, text].filter { !$0.isEmpty }.joined(separator: " ")
            if final { stable = caption }
        }
    }

    private static func distinct(_ speech: String, from playback: String) -> Bool {
        func tokens(_ text: String) -> [Substring] {
            text.lowercased().split { !$0.isLetter && !$0.isNumber }
        }
        let reference = Set(tokens(playback))
        let words = tokens(speech)
        return words.count >= 2 && words.allSatisfy { !reference.contains($0) }
    }

    func finish() {
        guard phase == .listening, !finishing else { return }
        guard started else {
            stopInput()
            phase = .paused
            return
        }
        finishing = true
        endpoint?.cancel()
        audio.finish()
    }

    private func ended() {
        let words = stable
        stopInput()
        caption = words
        guard !words.isEmpty else {
            if continuous { listen() } else { phase = .paused }
            return
        }
        phase = .review
        if continuous { confirm() }
    }

    func confirm() {
        guard phase == .review, !caption.isEmpty else { return }
        phase = .thinking
        if generating {
            pending = caption
        } else {
            interrupted = false
            generating = true
            send?(caption)
        }
    }

    func tool() {
        guard generating, !interrupted, phase != .approval else { return }
        audio.silence()
        stopInput()
        phase = .tool
        caption = ""
    }

    func play(_ phrase: String) {
        guard generating, !interrupted, phase != .approval, phase != .off else { return }
        output += " " + phrase
        caption = phrase
        phase = .speaking
        audio.speak(phrase)
        if continuous, capture == nil { openInput() }
    }

    private func cutOff() {
        playback?.cancel()
        audio.silence()
        interrupted = generating
        if generating { interrupt?() }
    }

    func completed() {
        guard generating else { return }
        generating = false
        if interrupted {
            interrupted = false
            if let pending {
                self.pending = nil
                caption = pending
                phase = .review
                confirm()
            }
            return
        }
        guard phase != .approval else { return }
        if phase != .speaking {
            resume()
            return
        }
        playback = Task { [weak self, audio] in
            do {
                while audio.speaking { try await Task.sleep(for: .milliseconds(20)) }
                try await Task.sleep(for: .milliseconds(120))
            } catch { return }
            guard let self, phase == .speaking else { return }
            stopInput()
            resume()
        }
    }

    private func resume() {
        if continuous { listen() } else { phase = .paused }
    }

    private func stopInput() {
        epoch += 1
        endpoint?.cancel()
        capture?.cancel()
        if started { audio.finish() }
        capture = nil
        stable = ""
        activeSpeech = false
        started = false
        finishing = false
        level = 0
    }

    func pause() {
        guard phase != .off else { return }
        stopInput()
        playback?.cancel()
        audio.silence()
        caption = ""
        output = ""
        pending = nil
        generating = false
        interrupted = false
        phase = .approval
    }

    func exit() {
        pause()
        phase = .off
        send = nil
        interrupt = nil
    }
}
