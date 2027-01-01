import SwiftUI

struct ModelMenu: View {
    @ObservedObject var chat: ChatViewModel
    let store: ModelStore

    var body: some View {
        Menu {
            Button("Verify or install local model (up to 3.1 GB)") {
                Task { await chat.installModel(store) }
            }
        } label: {
            HStack(spacing: DesignTokens.Spacing.xs) {
                Image(systemName: "cpu")
                    .foregroundStyle(.secondary)
                Text(chat.modelStatus ?? store.spec.displayName)
                    .lineLimit(1)
                GlassBadge(text: "Local")
            }
            .font(DesignTokens.Typography.caption)
            .padding(.horizontal, DesignTokens.Spacing.sm)
            .padding(.vertical, 6)
            .glassEffect(.regular, in: Capsule())
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .disabled(chat.isSending || chat.loading)
    }
}

extension ChatViewModel {
    func installModel(_ store: ModelStore) async {
        guard !loading, !isSending else { return }
        live.exit()
        voice.cancel()
        loading = true
        errorMessage = nil
        modelStatus = "Verifying…"
        defer { loading = false }
        do {
            _ = try await store.ensureAvailable { [weak self] progress in
                Task { @MainActor in
                    guard let self, self.loading else { return }
                    self.modelStatus = "Downloading \(progress.completedFiles)/\(progress.totalFiles)"
                }
            }
            modelStatus = "Verified · " + store.spec.displayName
        } catch {
            modelStatus = nil
            errorMessage = error.localizedDescription
        }
    }
}
