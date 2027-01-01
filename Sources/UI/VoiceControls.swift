import SwiftUI

struct VoiceControls: View {
    @ObservedObject var voice: VoiceSession
    @Binding var draft: String
    let busy: Bool
    @Environment(\.scenePhase) private var phase

    var body: some View {
        HStack(spacing: DesignTokens.Spacing.sm) {
            Button(voice.listening ? "Finish dictation" : "Dictate", systemImage: voice.listening ? "stop.circle.fill" : "mic") {
                if voice.listening { voice.finish() } else { voice.start() }
            }
            .keyboardShortcut("d", modifiers: [.option, .command])
            .disabled(busy)
            .foregroundStyle(voice.listening ? Color.red : Color.primary)
            .help("Dictate into draft (⌥⌘D)")
            Toggle("Speak replies", systemImage: voice.enabled ? "speaker.wave.2.fill" : "speaker.slash", isOn: $voice.enabled)
                .toggleStyle(.button)
                .help(voice.enabled ? "Stop and mute spoken replies" : "Speak new replies aloud")
        }
        .buttonStyle(.borderless)
        .labelStyle(.iconOnly)
        .onChange(of: voice.dictated) {
            if !voice.dictated.isEmpty { draft = voice.takeDraft(draft) }
        }
        .onChange(of: phase) {
            if phase != .active { voice.cancel() }
        }
        .onDisappear { voice.cancel() }
    }
}

struct VoiceCaption: View {
    @ObservedObject var voice: VoiceSession
    var body: some View {
        if voice.listening || voice.error != nil {
            Label(
                voice.error ?? (voice.caption.isEmpty ? "Listening…" : voice.caption),
                systemImage: voice.listening ? "waveform" : "exclamationmark.triangle"
            )
            .lineLimit(3)
            .padding(DesignTokens.Spacing.sm)
            .glassEffect(.regular, in: Capsule())
            .padding(.bottom, DesignTokens.Spacing.sm)
        }
    }
}
