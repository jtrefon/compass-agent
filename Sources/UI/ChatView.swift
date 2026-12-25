import SwiftUI

struct ChatView: View {
    @EnvironmentObject private var container: AppContainer
    @State private var draft = ""
    @FocusState private var composerFocused: Bool

    private static let suggestions = [
        "Summarize this workspace",
        "Find a likely bug",
        "Explain how this project is structured"
    ]

    var body: some View {
        ZStack {
            background
            VStack(spacing: 0) {
                header
                transcript
                if let error = container.chatViewModel.errorMessage {
                    errorBanner(error)
                }
                composer
            }
        }
        .frame(
            minWidth: DesignTokens.Control.windowMinWidth,
            minHeight: DesignTokens.Control.windowMinHeight
        )
        .sheet(isPresented: approvalBinding) {
            if let request = container.chatViewModel.pendingApproval {
                ApprovalCard(request: request) { granted in
                    container.chatViewModel.resolveApproval(granted)
                }
            }
        }
    }

    private var background: some View {
        LinearGradient(
            colors: [
                Color(nsColor: .windowBackgroundColor),
                Color.accentColor.opacity(0.06)
            ],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
        .ignoresSafeArea()
    }

    private var header: some View {
        HStack(spacing: DesignTokens.Spacing.sm) {
            Image(systemName: "sparkles")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(.tint)
            Text("Compass Agent")
                .font(.headline)
            Spacer(minLength: DesignTokens.Spacing.sm)
            headerPill(icon: "folder", text: container.workspaceName)
            headerPill(
                icon: "cpu",
                text: container.modelStore.spec.displayName,
                badge: "Local"
            )
        }
        .padding(.horizontal, DesignTokens.Spacing.lg)
        .padding(.vertical, DesignTokens.Spacing.md)
    }

    private func headerPill(icon: String, text: String, badge: String? = nil) -> some View {
        HStack(spacing: DesignTokens.Spacing.xs) {
            Image(systemName: icon)
                .font(DesignTokens.Typography.caption)
                .foregroundStyle(.secondary)
            Text(text)
                .font(DesignTokens.Typography.caption)
                .lineLimit(1)
            if let badge {
                GlassBadge(text: badge)
            }
        }
        .padding(.horizontal, DesignTokens.Spacing.sm)
        .padding(.vertical, 6)
        .glassEffect(.regular, in: Capsule())
    }

    private var transcript: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: DesignTokens.Spacing.md) {
                    if container.chatViewModel.messages.isEmpty {
                        emptyState
                    } else {
                        ForEach(container.chatViewModel.messages) { message in
                            MessageRow(message: message)
                                .id(message.id)
                        }
                    }
                }
                .padding(DesignTokens.Spacing.lg)
                .frame(maxWidth: DesignTokens.Control.maxContentWidth)
                .frame(maxWidth: .infinity)
            }
            .onChange(of: container.chatViewModel.messages.last?.content) { _, _ in
                guard let last = container.chatViewModel.messages.last else { return }
                withAnimation(.easeOut(duration: 0.15)) {
                    proxy.scrollTo(last.id, anchor: .bottom)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var emptyState: some View {
        VStack(spacing: DesignTokens.Spacing.md) {
            Image(systemName: "sparkles")
                .font(.system(size: 28, weight: .medium))
                .foregroundStyle(.tint)
            Text("What are we building?")
                .font(.title3.weight(.semibold))
            Text("Private by default — \(container.modelStore.spec.displayName) runs entirely on this Mac.")
                .font(DesignTokens.Typography.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            HStack(spacing: DesignTokens.Spacing.sm) {
                ForEach(Self.suggestions, id: \.self) { suggestion in
                    Button {
                        draft = suggestion
                        composerFocused = true
                    } label: {
                        Text(suggestion)
                            .font(DesignTokens.Typography.caption)
                            .padding(.horizontal, DesignTokens.Spacing.md)
                            .padding(.vertical, 6)
                    }
                    .buttonStyle(.plain)
                    .glassEffect(.regular, in: Capsule())
                }
            }
        }
        .padding(DesignTokens.Spacing.xl)
        .frame(maxWidth: .infinity)
        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: DesignTokens.Radius.lg, style: .continuous))
        .padding(.top, DesignTokens.Spacing.xl)
    }

    private func errorBanner(_ error: String) -> some View {
        HStack(spacing: DesignTokens.Spacing.sm) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
            Text(error)
                .font(DesignTokens.Typography.caption)
                .lineLimit(2)
            Spacer(minLength: DesignTokens.Spacing.sm)
            Button("Dismiss") {
                container.chatViewModel.errorMessage = nil
            }
            .buttonStyle(.plain)
            .font(.caption.weight(.semibold))
        }
        .padding(.horizontal, DesignTokens.Spacing.md)
        .padding(.vertical, DesignTokens.Spacing.sm)
        .glassEffect(.regular, in: Capsule())
        .padding(.horizontal, DesignTokens.Spacing.lg)
        .padding(.bottom, DesignTokens.Spacing.xs)
    }

    private var composer: some View {
        HStack(alignment: .bottom, spacing: DesignTokens.Spacing.sm) {
            TextEditor(text: $draft)
                .font(DesignTokens.Typography.body)
                .scrollContentBackground(.hidden)
                .focused($composerFocused)
                .frame(
                    minHeight: DesignTokens.Control.height,
                    maxHeight: DesignTokens.Control.composerMaxHeight
                )
                .overlay(alignment: .topLeading) {
                    if draft.isEmpty {
                        Text("Ask Compass Agent…")
                            .font(DesignTokens.Typography.body)
                            .foregroundStyle(.tertiary)
                            .padding(.top, 8)
                            .padding(.leading, 5)
                            .allowsHitTesting(false)
                    }
                }
            Button(action: sendOrStop) {
                Image(systemName: container.chatViewModel.isSending ? "stop.fill" : "arrow.up")
                    .font(.system(size: 13, weight: .bold))
                    .frame(width: 30, height: 30)
            }
            .buttonStyle(.plain)
            .glassEffect(
                container.chatViewModel.isSending
                    ? .regular.tint(.red.opacity(0.5))
                    : .regular.tint(.accentColor.opacity(0.7)),
                in: Circle()
            )
            .disabled(
                !container.chatViewModel.isSending
                    && draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            )
            .keyboardShortcut(.return, modifiers: .command)
            .accessibilityLabel(container.chatViewModel.isSending ? "Stop generating" : "Send message")
            .accessibilityIdentifier("composer.send")
        }
        .padding(DesignTokens.Spacing.md)
        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: DesignTokens.Radius.lg, style: .continuous))
        .padding(.horizontal, DesignTokens.Spacing.lg)
        .padding(.bottom, DesignTokens.Spacing.lg)
    }

    private var approvalBinding: Binding<Bool> {
        Binding(
            get: { container.chatViewModel.pendingApproval != nil },
            set: { presented in
                if !presented {
                    container.chatViewModel.resolveApproval(false)
                }
            }
        )
    }

    private func sendOrStop() {
        if container.chatViewModel.isSending {
            container.chatViewModel.stop()
            return
        }
        let text = draft
        draft = ""
        container.chatViewModel.send(text)
    }
}
