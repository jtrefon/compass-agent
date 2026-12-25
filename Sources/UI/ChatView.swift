import SwiftUI

struct ChatView: View {
    @EnvironmentObject private var container: AppContainer
    @State private var draft = ""

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: DesignTokens.Spacing.md) {
                    ForEach(container.chatViewModel.messages) { message in
                        MessageView(message: message)
                    }
                }
                .padding(DesignTokens.Spacing.lg)
                .frame(maxWidth: DesignTokens.Control.maxContentWidth)
                .frame(maxWidth: .infinity)
            }

            if let error = container.chatViewModel.errorMessage {
                Text(error)
                    .font(DesignTokens.Typography.caption)
                    .foregroundStyle(.red)
                    .padding(.horizontal, DesignTokens.Spacing.lg)
            }

            ComposerView(
                draft: $draft,
                isSending: container.chatViewModel.isSending,
                onSend: { text in
                    container.chatViewModel.send(text)
                    draft = ""
                },
                onStop: { container.chatViewModel.stop() }
            )
        }
        .background(.background)
        .alert(
            "Approve command?",
            isPresented: Binding(
                get: { container.chatViewModel.pendingApproval != nil },
                set: { if !$0 { container.chatViewModel.resolveApproval(false) } }
            )
        ) {
            Button("Deny", role: .cancel) { container.chatViewModel.resolveApproval(false) }
            Button("Allow") { container.chatViewModel.resolveApproval(true) }
        } message: {
            if let request = container.chatViewModel.pendingApproval {
                Text("\(request.toolName) [\(request.tier.rawValue)] — \(request.summary)")
            }
        }
    }
}

private struct MessageView: View {
    let message: ChatMessage

    var body: some View {
        VStack(alignment: .leading, spacing: DesignTokens.Spacing.xs) {
            switch message.role {
            case .user:
                Text("You")
                    .font(DesignTokens.Typography.caption)
                    .foregroundStyle(.secondary)
                Text(message.content)
            case .assistant:
                Text("Compass Agent")
                    .font(DesignTokens.Typography.caption)
                    .foregroundStyle(.secondary)
                if !message.content.isEmpty {
                    Text((try? AttributedString(markdown: message.content)) ?? AttributedString(message.content))
                }
                ForEach(message.toolCalls, id: \.id) { call in
                    Text("Tool: \(call.name)")
                        .font(DesignTokens.Typography.mono)
                        .foregroundStyle(.secondary)
                }
            case .tool:
                if let result = message.toolResult {
                    Text("\(result.toolName) \(result.isError ? "failed" : "ok")")
                        .font(DesignTokens.Typography.caption)
                        .foregroundStyle(result.isError ? .red : .secondary)
                    Text(result.content)
                        .font(DesignTokens.Typography.mono)
                        .textSelection(.enabled)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct ComposerView: View {
    @Binding var draft: String
    let isSending: Bool
    let onSend: (String) -> Void
    let onStop: () -> Void
    @FocusState private var focused: Bool

    var body: some View {
        HStack(alignment: .lastTextBaseline, spacing: DesignTokens.Spacing.sm) {
            TextEditor(text: $draft)
                .font(DesignTokens.Typography.body)
                .focused($focused)
                .frame(minHeight: DesignTokens.Control.height, maxHeight: 160)
            if isSending {
                Button("Stop", action: onStop)
            } else {
                Button("Send") {
                    onSend(draft)
                }
                .disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                .keyboardShortcut(.return, modifiers: .command)
            }
        }
        .padding(DesignTokens.Spacing.md)
        .overlay(Rectangle().frame(height: 1).foregroundStyle(.separator), alignment: .top)
    }
}
