import Foundation
import SwiftUI

enum VoiceFailure: Error {
    case permission, language, device

    var guidance: String {
        switch self {
        case .permission: "Allow microphone access in System Settings → Privacy & Security."
        case .language: "Install speech assets for your Mac’s language before dictating."
        case .device: "Check your audio input and try dictating again."
        }
    }
}

@MainActor
protocol VoiceIO {
    func listen(_ update: @escaping @MainActor (String, Bool) -> Void) async throws
    func finish()
    func speak(_ phrase: String)
    func silence()
}

@MainActor
final class VoiceSession: ObservableObject {
    @Published private(set) var listening = false
    @Published private(set) var caption = ""
    @Published private(set) var dictated = ""
    @Published private(set) var error: String?
    @Published var enabled = false {
        didSet { if !enabled { interrupt() } }
    }

    private let audio: any VoiceIO
    private var capture: Task<Void, Never>?
    private var captureStarted = false
    private var epoch = 0
    private var stable = ""
    private weak var conversation: LiveConversation?
    private var reading = false
    private var messageID: UUID?
    private var offset = 0

    init(audio: any VoiceIO = NativeVoice()) {
        self.audio = audio
    }

    func start() {
        guard !listening else { return }
        interrupt()
        error = nil
        listening = true
        capture = Task { [weak self, audio, epoch] in
            do {
                try Task.checkCancellation()
                self?.captureStarted = true
                try await audio.listen { [weak self] words, final in
                    guard let self, self.epoch == epoch else { return }
                    let preview = self.stable + words
                    self.caption = preview
                    if final { self.stable = preview }
                }
            } catch {
                guard !Task.isCancelled else { return }
                self?.error = ((error as? VoiceFailure) ?? .device).guidance
                self?.reset()
                return
            }
            guard !Task.isCancelled, let self else { return }
            dictated = stable.trimmingCharacters(in: .whitespacesAndNewlines)
            reset()
        }
    }

    func finish() {
        guard captureStarted else {
            capture?.cancel()
            reset()
            return
        }
        audio.finish()
    }

    func takeDraft(_ draft: String) -> String {
        defer { dictated = "" }
        return [draft, dictated].filter { !$0.isEmpty }.joined(separator: " ")
    }

    func cancel() {
        capture?.cancel()
        if captureStarted { audio.finish() }
        dictated = ""
        reset()
        interrupt()
    }

    private func reset() {
        epoch += 1
        capture = nil
        captureStarted = false
        listening = false
        stable = ""
        caption = ""
    }

    func beginReply(conversation: LiveConversation? = nil) {
        cancel()
        self.conversation = conversation
        reading = enabled || conversation != nil
    }

    private func interrupt() {
        reading = false
        conversation = nil
        audio.silence()
    }

    func read(_ message: ChatMessage?, final: Bool = false) {
        guard reading, let message, message.role == .assistant, message.toolCalls.isEmpty,
              message.isIncomplete != true else { return }
        if messageID != message.id {
            messageID = message.id
            offset = 0
        }
        let text = message.content
        let tail = text.dropFirst(offset)
        var start = tail.startIndex
        for index in tail.indices where ".!?\n".contains(tail[index]) {
            let end = tail.index(after: index)
            guard end < tail.endIndex, tail[end].isWhitespace || tail[index] == "\n" else { continue }
            enqueue(tail[start ..< end])
            start = end
        }
        offset = text.distance(from: text.startIndex, to: start)
        if final {
            enqueue(tail[start...])
            reading = false
        }
    }

    private func enqueue(_ fragment: Substring) {
        let phrase = fragment.trimmingCharacters(in: .whitespacesAndNewlines)
        let sensitive = ["password", "secret", "token", "bearer", "api_key", "api key", "sk-", "private key", "`"]
        guard reading, !phrase.isEmpty else { return }
        guard !sensitive.contains(where: phrase.localizedCaseInsensitiveContains) else {
            interrupt()
            return
        }
        if let conversation { conversation.play(phrase) } else { audio.speak(phrase) }
    }
}
