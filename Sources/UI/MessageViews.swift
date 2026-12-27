import SwiftUI
import Textual

struct MessageRow: View {
    let message: ChatMessage

    var body: some View {
        switch message.role {
        case .user:
            userRow
        case .assistant:
            assistantRow
        case .tool:
            toolRow
        }
    }

    private var userRow: some View {
        HStack {
            Spacer(minLength: 60)
            Text(message.content)
                .textSelection(.enabled)
                .padding(.horizontal, DesignTokens.Spacing.md)
                .padding(.vertical, DesignTokens.Spacing.sm)
                .glassEffect(
                    .regular.tint(.accentColor.opacity(0.22)),
                    in: RoundedRectangle(cornerRadius: DesignTokens.Radius.md, style: .continuous)
                )
        }
    }

    private var assistantRow: some View {
        VStack(alignment: .leading, spacing: DesignTokens.Spacing.sm) {
            HStack(spacing: DesignTokens.Spacing.xs) {
                Image(systemName: "sparkles")
                    .font(.caption)
                    .foregroundStyle(.tint)
                Text("Compass Agent")
                    .font(DesignTokens.Typography.caption)
                    .foregroundStyle(.secondary)
                if message.isIncomplete == true {
                    GlassBadge(text: "Stopped")
                }
            }
            if let reasoning = message.reasoning, !reasoning.isEmpty {
                DisclosureGroup {
                    Text(reasoning)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                        .padding(.top, DesignTokens.Spacing.xs)
                } label: {
                    Text("Reasoning")
                        .font(DesignTokens.Typography.caption)
                        .foregroundStyle(.secondary)
                }
            }
            if !message.content.isEmpty {
                StructuredText(markdown: MarkdownImagePolicy.sanitized(MarkdownLineBreaks.promoted(message.content)))
                    // App overrides first: structuredTextStyle sets the same
                    // environment keys, and the innermost modifier wins.
                    .textual.imageAttachmentLoader(.image(named: MarkdownImagePolicy.offlineAsset))
                    .textual.emojiAttachmentLoader(.emoji(named: MarkdownImagePolicy.offlineAsset))
                    .textual.inlineStyle(CompassMarkdownStyle.inlineStyle)
                    .textual.headingStyle(CompassHeadingStyle())
                    .textual.structuredTextStyle(.gitHub)
                    .textual.highlighterTheme(CompassMarkdownStyle.highlighterTheme)
                    .textual.textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            if !message.toolCalls.isEmpty {
                toolCallChips
            }
        }
        .padding(DesignTokens.Spacing.md)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: DesignTokens.Radius.md, style: .continuous))
    }

    private var toolCallChips: some View {
        HStack(spacing: DesignTokens.Spacing.xs) {
            ForEach(message.toolCalls, id: \.id) { call in
                HStack(spacing: DesignTokens.Spacing.xs) {
                    Image(systemName: "terminal")
                        .font(.caption2)
                    Text(call.name)
                        .font(.caption.weight(.semibold))
                    if let summary = Self.argumentSummary(call.arguments) {
                        Text(summary)
                            .font(DesignTokens.Typography.mono)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                .padding(.horizontal, DesignTokens.Spacing.sm)
                .padding(.vertical, 4)
                .glassEffect(.regular, in: Capsule())
            }
        }
    }

    @ViewBuilder
    private var toolRow: some View {
        if let result = message.toolResult {
            VStack(alignment: .leading, spacing: DesignTokens.Spacing.xs) {
                HStack(spacing: DesignTokens.Spacing.xs) {
                    Image(systemName: result.isError ? "xmark.octagon.fill" : "checkmark.circle.fill")
                        .foregroundStyle(result.isError ? .red : .green)
                    Text(result.toolName)
                        .font(.caption.weight(.semibold))
                    Text(result.isError ? "failed" : "ok")
                        .font(DesignTokens.Typography.caption)
                        .foregroundStyle(.secondary)
                }
                Text(result.content)
                    .font(DesignTokens.Typography.mono)
                    .lineLimit(8)
                    .textSelection(.enabled)
            }
            .padding(DesignTokens.Spacing.md)
            .frame(maxWidth: .infinity, alignment: .leading)
            .glassEffect(.regular, in: RoundedRectangle(cornerRadius: DesignTokens.Radius.sm, style: .continuous))
        }
    }

    static func argumentSummary(_ arguments: JSONValue) -> String? {
        guard case let .object(object) = arguments, !object.isEmpty else { return nil }
        let parts = object.keys.sorted().compactMap { key -> String? in
            guard let value = object[key] else { return nil }
            switch value {
            case let .string(string): return "\(key): \(string)"
            case let .int(int): return "\(key): \(int)"
            case let .bool(bool): return "\(key): \(bool)"
            case let .double(double): return "\(key): \(double)"
            default: return key
            }
        }
        return parts.isEmpty ? nil : parts.joined(separator: ", ")
    }
}

struct GlassBadge: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.caption2.weight(.semibold))
            .padding(.horizontal, DesignTokens.Spacing.xs + DesignTokens.Spacing.xxs)
            .padding(.vertical, DesignTokens.Spacing.xxs)
            .glassEffect(.regular, in: Capsule())
    }
}
