import SwiftUI

struct LiveLauncher: View {
    @ObservedObject var model: ChatViewModel
    @ObservedObject var live: LiveConversation
    @AppStorage("liveConversationShortcut") private var shortcut = LiveShortcut.voice

    var body: some View {
        let active = live.phase != .off
        Button(active ? "End conversation" : "Start voice conversation", systemImage: active ? "phone.down.fill" : "waveform.circle.fill") {
            if active { model.endLive() } else { model.startLive() }
        }
        .keyboardShortcut(KeyEquivalent(Character(shortcut.rawValue)), modifiers: [.option, .command])
        .labelStyle(.iconOnly)
        .buttonStyle(.borderless)
        .foregroundStyle(active ? Color.red : Color.accentColor)
        .font(.title2)
        .help("Voice conversation (⌥⌘\(shortcut.rawValue.uppercased())). Secondary click to change shortcut.")
        .disabled(!active && (model.isSending || model.attachment != nil))
        .contextMenu {
            Picker("Conversation shortcut", selection: $shortcut) {
                ForEach(LiveShortcut.allCases, id: \.self) { key in
                    Text("⌥⌘\(key.rawValue.uppercased())").tag(key)
                }
            }
        }
    }
}

struct LiveVoicePanel: View {
    @ObservedObject var live: LiveConversation
    let end: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduced

    private var tint: Color {
        switch live.phase {
        case .approval: .orange
        case .thinking, .tool: .indigo
        case .speaking: .teal
        default: .accentColor
        }
    }

    var body: some View {
        HStack(spacing: DesignTokens.Spacing.md) {
            meter
            VStack(alignment: .leading, spacing: DesignTokens.Spacing.xs) {
                HStack {
                    Text(live.phase.label).font(.headline)
                    if live.phase == .approval { Image(systemName: "lock.shield.fill") }
                }
                .foregroundStyle(tint)
                Text(subtitle)
                    .font(.callout)
                    .lineLimit(3)
                    .textSelection(.enabled)
            }
            .accessibilityElement(children: .combine)
            Spacer(minLength: 0)
            actions
            Button("End conversation", systemImage: "phone.down.fill", action: end)
                .buttonStyle(.borderedProminent)
                .tint(.red)
                .labelStyle(.iconOnly)
                .keyboardShortcut(.cancelAction)
                .help("End conversation (Esc)")
        }
        .padding(DesignTokens.Spacing.md)
        .glassEffect(.regular.tint(tint.opacity(0.09)), in: RoundedRectangle(cornerRadius: 22))
        .padding(.horizontal, DesignTokens.Spacing.lg)
        .padding(.bottom, DesignTokens.Spacing.sm)
    }

    private var subtitle: String {
        if live.phase == .approval { return "Audio paused. Review the request on screen." }
        if !live.caption.isEmpty { return live.caption }
        if live.phase == .tool { return "Working in your folder" }
        return live.continuous ? "On-device · Hands-free" : "On-device · Review before sending"
    }

    @ViewBuilder private var actions: some View {
        switch live.phase {
        case .listening:
            Button("Finish", action: live.finish)
        case .review:
            Button("Retry", action: live.talk)
            Button("Send", action: live.confirm).buttonStyle(.borderedProminent)
        case .paused:
            Button("Talk", systemImage: "mic.fill", action: live.talk)
        case .speaking, .thinking:
            Button("Interrupt", systemImage: "hand.raised.fill", action: live.talk)
        case .off, .tool, .approval:
            EmptyView()
        }
    }

    private var meter: some View {
        TimelineView(.animation(minimumInterval: 1 / 24, paused: reduced || live.phase != .speaking)) { timeline in
            let time = timeline.date.timeIntervalSinceReferenceDate
            let amplitude = reduced ? 0.3 : live.phase == .speaking ? (sin(time * 6) + 1.4) / 3 : live.level
            HStack(spacing: 3) {
                ForEach(0 ..< 11, id: \.self) { index in
                    let weight = abs(sin(Double(index + 1) * 1.72))
                    Capsule().frame(width: 3, height: 5 + weight * (5 + 32 * amplitude))
                }
            }
            .foregroundStyle(.linearGradient(colors: [tint, .purple, tint], startPoint: .leading, endPoint: .trailing))
            .animation(reduced ? nil : .easeOut(duration: 0.09), value: amplitude)
        }
        .frame(width: 66, height: 46)
        .accessibilityHidden(true)
    }
}
