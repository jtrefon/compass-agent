import Foundation
import SwiftUI

@MainActor
final class ChatViewModel: ObservableObject {
    let voice = VoiceSession()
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

    init(loop: AgentLoop, history: WorkspaceHistory? = nil) {
        self.history = history
        self.loop = loop
    }

    func send(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty || attachment != nil, !loading, !isSending else { return }
        voice.beginReply()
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
                    self.voice.read(transcript.last)
                }
                messages = final
                voice.read(final.last, final: true)
            } catch {
                voice.cancel()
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
        }
    }

    func stop() {
        voice.cancel()
        activeTask?.cancel()
        resolveApproval(false)
        let signal = activeSignal
        Task { await signal?.cancel() }
    }

    func requestApproval(_ request: ApprovalRequest) async -> Bool {
        guard activeTask?.isCancelled != true, !Task.isCancelled else { return false }
        voice.cancel()
        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                pendingApproval = request
                approvalContinuation = continuation
            }
        } onCancel: { Task { @MainActor in self.resolveApproval(false) } }
    }

    func resolveApproval(_ granted: Bool) {
        pendingApproval = nil
        approvalContinuation?.resume(returning: granted)
        approvalContinuation = nil
    }
}
