import Foundation
import SwiftUI

@MainActor
final class ChatViewModel: ObservableObject {
    @Published private(set) var messages: [ChatMessage] = []
    @Published private(set) var isSending = false
    @Published var attachment: VisualInput?
    @Published var errorMessage: String?
    @Published private(set) var pendingApproval: ApprovalRequest?

    private let loop: AgentLoop
    private var activeTask: Task<Void, Never>?
    private var activeSignal: AgentSignal?
    private var approvalContinuation: CheckedContinuation<Bool, Never>?

    init(loop: AgentLoop) {
        self.loop = loop
    }

    func send(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty || attachment != nil, !isSending else { return }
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
                let final = try await loop.run(messages: messages, signal: signal) { [weak self] transcript in
                    self?.messages = transcript
                }
                messages = final
            } catch {
                if AgentLoop.isCancellation(error) {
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
            isSending = false
            activeTask = nil
            activeSignal = nil
        }
    }

    func stop() {
        activeTask?.cancel()
        resolveApproval(false)
        let signal = activeSignal
        Task { await signal?.cancel() }
    }

    func requestApproval(_ request: ApprovalRequest) async -> Bool {
        guard activeTask?.isCancelled != true, !Task.isCancelled else { return false }
        return await withCheckedContinuation { continuation in
            pendingApproval = request
            approvalContinuation = continuation
        }
    }

    func resolveApproval(_ granted: Bool) {
        pendingApproval = nil
        approvalContinuation?.resume(returning: granted)
        approvalContinuation = nil
    }
}
