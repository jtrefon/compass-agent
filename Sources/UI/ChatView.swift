import SwiftUI

struct ChatView: View {
    @EnvironmentObject private var container: AppContainer

    var body: some View {
        ChatSurface(viewModel: container.chatViewModel)
            .id(ObjectIdentifier(container.chatViewModel))
    }
}

/// Owns observation of the chat view model: a plain `let` on AppContainer never
/// fires AppContainer's objectWillChange, so a view that only observes the
/// container never re-renders while the model streams (SPEC-007-AC1).
private struct ChatSurface: View {
    @ObservedObject private var viewModel: ChatViewModel
    @EnvironmentObject private var container: AppContainer
    @State private var showingHistory = false
    @State private var choosingFolder = false
    @State private var draft = ""
    @State private var composerHeight: CGFloat = DesignTokens.Control.height
    @FocusState private var composerFocused: Bool

    init(viewModel: ChatViewModel) {
        _viewModel = ObservedObject(wrappedValue: viewModel)
    }

    var body: some View {
        ZStack {
            background
            VStack(spacing: 0) {
                header
                HStack(spacing: 0) {
                    if showingHistory { HistoryPanel(model: viewModel) }
                    transcript
                }
                if let error = viewModel.errorMessage {
                    errorBanner(error)
                }
                VoiceCaption(voice: viewModel.voice)
                composer.disabled(viewModel.loading)
            }
        }
        .frame(
            minWidth: DesignTokens.Control.windowMinWidth,
            minHeight: DesignTokens.Control.windowMinHeight
        )
        .task {
            if viewModel.history != nil, viewModel.messages.isEmpty { await viewModel.open() }
        }
        .sheet(isPresented: approvalBinding) {
            if let request = viewModel.pendingApproval {
                ApprovalCard(request: request) { granted in
                    viewModel.resolveApproval(granted)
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
            if viewModel.history != nil {
                Button("History", systemImage: "sidebar.left") { showingHistory.toggle() }
                    .labelStyle(.iconOnly)
                    .help(viewModel.isSending ? "Wait for this turn to finish." : "Conversation history")
            }
            WorkspacePicker(container: container, choosingFolder: $choosingFolder)
                .disabled(viewModel.isSending)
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
                // Non-lazy: lazy stacks do not materialize offscreen rows, so
                // scrollTo targets below the fold silently fail mid-stream.
                VStack(alignment: .leading, spacing: DesignTokens.Spacing.md) {
                    if viewModel.messages.isEmpty {
                        emptyState
                    } else {
                        ForEach(viewModel.messages) { message in
                            MessageRow(message: message)
                                .id(message.id)
                        }
                        Color.clear
                            .frame(height: 1)
                            .id(Self.bottomSentinel)
                    }
                }
                .padding(DesignTokens.Spacing.lg)
                .frame(maxWidth: DesignTokens.Control.maxContentWidth)
                .frame(maxWidth: .infinity)
            }
            .onChange(of: viewModel.messages.last?.content) { _, _ in
                proxy.scrollTo(Self.bottomSentinel)
            }
            .onChange(of: viewModel.messages.count) { _, _ in
                proxy.scrollTo(Self.bottomSentinel)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private static let bottomSentinel = "transcript-bottom"

    private var emptyState: some View {
        VStack(spacing: DesignTokens.Spacing.md) {
            Image(systemName: "sparkles")
                .font(.system(size: 28, weight: .medium))
                .foregroundStyle(.tint)
            Text("What would you like to explore?")
                .font(.title3.weight(.semibold))
            Text("Private by default — \(container.modelStore.spec.displayName) runs entirely on this Mac.")
                .font(DesignTokens.Typography.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            if container.workspaceRoot == nil {
                Text("Choose a folder above to explore files.")
                    .foregroundStyle(.secondary)
            }
            HStack(spacing: DesignTokens.Spacing.sm) {
                ForEach(container.suggestions, id: \.self) { suggestion in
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
                viewModel.errorMessage = nil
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
}

extension ChatSurface {
    private var composer: some View {
        HStack(alignment: .bottom, spacing: DesignTokens.Spacing.sm) {
            AttachmentControl(model: viewModel)
            VoiceControls(voice: viewModel.voice, draft: $draft, busy: viewModel.isSending)
            TextEditor(text: $draft)
                .font(DesignTokens.Typography.body)
                .scrollContentBackground(.hidden)
                .focused($composerFocused)
                .frame(height: composerHeight)
                .background(composerHeightProbe)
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
                Image(systemName: viewModel.isSending ? "stop.fill" : "arrow.up")
                    .font(.system(size: 13, weight: .bold))
                    .frame(width: 30, height: 30)
            }
            .buttonStyle(.plain)
            .glassEffect(
                viewModel.isSending
                    ? .regular.tint(.red.opacity(0.5))
                    : .regular.tint(.accentColor.opacity(0.7)),
                in: Circle()
            )
            .disabled(
                !viewModel.isSending
                    && viewModel.attachment == nil && draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            )
            .keyboardShortcut(.return, modifiers: .command)
            .accessibilityLabel(viewModel.isSending ? "Stop generating" : "Send message")
            .accessibilityIdentifier("composer.send")
        }
        .padding(DesignTokens.Spacing.md)
        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: DesignTokens.Radius.lg, style: .continuous))
        .padding(.horizontal, DesignTokens.Spacing.lg)
        .padding(.bottom, DesignTokens.Spacing.lg)
        .dropDestination(for: URL.self, action: viewModel.acceptDrop)
        .onPreferenceChange(ComposerHeightKey.self) { measured in
            composerHeight = ComposerHeight.clamp(measured: measured)
        }
    }

    /// Hidden mirror of the draft that measures the height the composer needs;
    /// TextEditor is vertically greedy and would otherwise pin to max height.
    private var composerHeightProbe: some View {
        Text(draft.isEmpty ? "Ask Compass Agent…" : draft)
            .font(DesignTokens.Typography.body)
            .padding(.horizontal, 5)
            .padding(.vertical, 8)
            .fixedSize(horizontal: false, vertical: true)
            .hidden()
            .background(
                GeometryReader { geo in
                    Color.clear.preference(key: ComposerHeightKey.self, value: geo.size.height)
                }
            )
    }

    private var approvalBinding: Binding<Bool> {
        Binding(
            get: { viewModel.pendingApproval != nil },
            set: { presented in
                if !presented {
                    viewModel.resolveApproval(false)
                }
            }
        )
    }

    private func sendOrStop() {
        if viewModel.isSending {
            viewModel.stop()
            return
        }
        let text = draft
        draft = ""
        viewModel.send(text)
    }
}

private struct ComposerHeightKey: PreferenceKey {
    static var defaultValue: CGFloat { 0 }
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = nextValue()
    }
}
