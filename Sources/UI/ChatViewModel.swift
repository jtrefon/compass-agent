import Foundation
import SwiftUI

@MainActor
final class ChatViewModel: ObservableObject {
    let voice: VoiceSession
    let live: LiveConversation
    let history: WorkspaceHistory?
    @Published var modelStatus: String?
    @Published var loading = false
    @Published var rows: [ConversationStore.Row] = []
    @Published var messages: [ChatMessage] = []
    @Published private(set) var isSending = false
    @Published var attachment: VisualInput?
    @Published var errorMessage: String?
    @Published private(set) var pendingApproval: ApprovalRequest?

    private let loop: AgentLoop
    private var activeTask: Task<Void, Never>?
    private var activeSignal: AgentSignal?
    private var approvalContinuation: CheckedContinuation<Bool, Never>?

    init(
        loop: AgentLoop, history: WorkspaceHistory? = nil, audio: any LiveAudio = NativeVoice(),
        liveQualified: Bool = LiveQualification.approved()
    ) {
        voice = VoiceSession(audio: audio)
        live = LiveConversation(audio: audio, qualified: liveQualified)
        self.history = history
        self.loop = loop
    }

    func startLive() {
        guard !isSending, !loading, pendingApproval == nil, attachment == nil, live.phase == .off else { return }
        voice.cancel()
        live.start(send: { [weak self] text in
            guard let self, attachment == nil, !loading, !isSending, pendingApproval == nil else {
                self?.endLive()
                return
            }
            send(text, spoken: true)
        }, interrupt: { [weak self] in self?.cancelGeneration() })
    }

    func endLive() {
        guard live.phase != .off else { return }
        stop()
    }

    func send(_ text: String) {
        send(text, spoken: false)
    }

    private func send(_ text: String, spoken: Bool) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty || attachment != nil, !loading, !isSending else { return }
        if !spoken { live.exit() }
        voice.beginReply(conversation: spoken ? live : nil)
        errorMessage = nil
        for index in messages.indices { messages[index].visual = nil }
        var input = ChatMessage(role: .user, content: trimmed.isEmpty ? "Describe this image." : trimmed)
        input.visual = attachment
        attachment = nil
        messages.append(input)
        isSending = true
        let signal = AgentSignal()
        activeSignal = signal

        activeTask = Task {
            do {
                try await history?.save(messages)
                let final = try await loop.run(messages: messages, signal: signal) { transcript in
                    self.messages = transcript
                    if transcript.last?.toolCalls.isEmpty == false || transcript.last?.role == .tool { self.live.tool() }
                    self.voice.read(transcript.last)
                }
                messages = final
                voice.read(final.last, final: true)
            } catch {
                if !spoken || !Task.isCancelled {
                    voice.cancel()
                    live.exit()
                }
                if AgentLoop.isCancellation(error) || error is RunLimit {
                    if error is RunLimit { errorMessage = error.localizedDescription }
                    if let last = messages.indices.last, messages[last].role == .assistant {
                        messages[last].isIncomplete = true
                    }
                } else {
                    if let last = messages.indices.last, messages[last].role == .assistant {
                        messages.remove(at: last)
                    }
                    errorMessage = error.localizedDescription
                }
            }
            do {
                try await history?.save(messages)
                rows = try await history?.rows() ?? []
            } catch { errorMessage = error.localizedDescription }
            isSending = false
            activeTask = nil
            activeSignal = nil
            if spoken { live.completed() }
        }
    }

    func stop() {
        live.exit()
        voice.cancel()
        cancelGeneration()
    }

    private func cancelGeneration() {
        activeTask?.cancel()
        resolveApproval(false)
        let signal = activeSignal
        Task { await signal?.cancel() }
    }

    func requestApproval(_ request: ApprovalRequest) async -> Bool {
        guard activeTask?.isCancelled != true, !Task.isCancelled else { return false }
        live.pause()
        voice.cancel()
        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                pendingApproval = request
                approvalContinuation = continuation
            }
        } onCancel: { Task { @MainActor in self.resolveApproval(false) } }
    }

    func resolveApproval(_ granted: Bool) {
        if live.phase == .approval { live.exit() }
        pendingApproval = nil
        approvalContinuation?.resume(returning: granted)
        approvalContinuation = nil
    }
}
