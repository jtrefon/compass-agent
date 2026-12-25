import Foundation
import SwiftUI

@MainActor
final class ChatViewModel: ObservableObject {
    @Published private(set) var messages: [ChatMessage] = []
    @Published private(set) var isSending = false
    @Published var errorMessage: String?
    @Published private(set) var pendingApproval: ApprovalRequest?

    private let loop: AgentLoop
    private let signal: AgentSignal
    private var approvalContinuation: CheckedContinuation<Bool, Never>?

    init(loop: AgentLoop, signal: AgentSignal) {
        self.loop = loop
        self.signal = signal
    }

    func send(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !isSending else { return }
        errorMessage = nil
        let userMessage = ChatMessage(role: .user, content: trimmed)
        messages.append(userMessage)
        isSending = true

        Task {
            do {
                _ = try await loop.run(messages: messages, signal: signal) { [weak self] transcript in
                    self?.messages = transcript
                }
            } catch {
                errorMessage = String(describing: error)
            }
            isSending = false
        }
    }

    func stop() {
        Task { await signal.cancel() }
    }

    func requestApproval(_ request: ApprovalRequest) async -> Bool {
        await withCheckedContinuation { continuation in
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
