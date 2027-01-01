import AppKit
@testable import CompassAgent
import SwiftUI
import Testing

/// Operator-driven qualification in the test host. No workspace or tool access.
@MainActor
struct LiveRouteTrial {
    private nonisolated static let marker = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        .deletingLastPathComponent().appendingPathComponent(".build/run-live-route")

    // spec: SPEC-050-AC3
    @Test(.enabled(if: FileManager.default.fileExists(atPath: marker.path)), .timeLimit(.minutes(30)))
    func foregroundConversation() async throws {
        try #require(ModelStore().state().isInstalled)
        let container = AppContainer()
        let chat = ChatViewModel(loop: container.loop, liveQualified: true)
        let window = try #require(NSApp.windows.first { $0.isVisible && $0.canBecomeKey })
        let original = window.contentView
        let host = NSHostingView(rootView: RoutePanel(chat: chat, live: chat.live))
        window.contentView = host
        defer {
            chat.endLive()
            window.contentView = original
        }
        try #require(await waitMain(timeout: .seconds(90)) { chat.live.phase != .off })
        try #require(await waitMain(timeout: .seconds(1600)) { chat.live.phase == .off })
        #expect(chat.messages.contains { $0.role == .assistant && !$0.content.isEmpty })
        #expect(chat.pendingApproval == nil)
    }
}

private struct RoutePanel: View {
    @ObservedObject var chat: ChatViewModel
    @ObservedObject var live: LiveConversation
    var body: some View {
        VStack {
            Text("Live qualification · No workspace · Automatic submission")
            if live.phase == .off {
                Button("Start microphone and spoken replies", action: chat.startLive)
            } else {
                LiveVoicePanel(live: live, end: chat.endLive)
            }
            if let error = chat.errorMessage { Text(error) }
        }
        .padding()
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.willResignActiveNotification)) { _ in
            chat.endLive()
        }
        .onDisappear { chat.endLive() }
    }
}
