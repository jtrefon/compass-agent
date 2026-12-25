import Foundation
import SwiftUI

@MainActor
final class ChatViewModel: ObservableObject {
    @Published private(set) var messages: [ChatMessage] = []
    @Published private(set) var isSending = false
    @Published var errorMessage: String?
    @Published private(set) var pendingApproval: ApprovalRequest?

    private let loop: AgentLoop
    private var activeSignal: AgentSignal?
    private var approvalContinuation: CheckedContinuation<Bool, Never>?

    init(loop: AgentLoop) {
        self.loop = loop
    }

    func send(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !isSending else { return }
        errorMessage = nil
        messages.append(ChatMessage(role: .user, content: trimmed))
        isSending = true
        let signal = AgentSignal()
        activeSignal = signal

        Task {
            do {
                let final = try await loop.run(messages: messages, signal: signal) { [weak self] transcript in
                    self?.messages = transcript
                }
                messages = final
            } catch {
                if Self.isCancellation(error) {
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
            activeSignal = nil
        }
    }

    func stop() {
        let signal = activeSignal
        Task { await signal?.cancel() }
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

    private static func isCancellation(_ error: Error) -> Bool {
        if let toolError = error as? ToolError, case .cancelled = toolError { return true }
        if let providerError = error as? ModelProviderError, providerError == .cancelled { return true }
        return error is CancellationError
    }
}
