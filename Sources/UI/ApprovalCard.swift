import SwiftUI

struct ApprovalCard: View {
    let request: ApprovalRequest
    let onResolve: @MainActor (Bool) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: DesignTokens.Spacing.md) {
            HStack(spacing: DesignTokens.Spacing.sm) {
                Image(systemName: "shield.lefthalf.filled")
                    .font(.title3)
                    .foregroundStyle(.orange)
                Text("Approve \(request.toolName)?")
                    .font(.headline)
                Spacer(minLength: DesignTokens.Spacing.sm)
                Text(request.tier.rawValue)
                    .font(.caption.weight(.semibold))
                    .padding(.horizontal, DesignTokens.Spacing.sm)
                    .padding(.vertical, 3)
                    .glassEffect(.regular, in: Capsule())
            }
            Text(request.summary)
                .font(DesignTokens.Typography.mono)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(DesignTokens.Spacing.md)
                .glassEffect(.regular, in: RoundedRectangle(cornerRadius: DesignTokens.Radius.sm, style: .continuous))
            HStack {
                Spacer()
                Button("Deny") { onResolve(false) }
                    .buttonStyle(.plain)
                    .keyboardShortcut(.cancelAction)
                    .padding(.horizontal, DesignTokens.Spacing.md)
                    .padding(.vertical, DesignTokens.Spacing.sm)
                    .glassEffect(.regular, in: Capsule())
                Button("Allow") { onResolve(true) }
                    .buttonStyle(.plain)
                    .keyboardShortcut(.defaultAction)
                    .padding(.horizontal, DesignTokens.Spacing.md)
                    .padding(.vertical, DesignTokens.Spacing.sm)
                    .glassEffect(.regular.tint(.accentColor.opacity(0.5)), in: Capsule())
            }
        }
        .padding(DesignTokens.Spacing.xl)
        .frame(width: DesignTokens.Control.approvalWidth)
        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: DesignTokens.Radius.lg, style: .continuous))
    }
}
