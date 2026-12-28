import SwiftUI

@main
struct CompassAgentApp: App {
    @State private var container: AppContainer

    init() {
        _container = State(initialValue: AppContainer())
    }

    var body: some Scene {
        Window("Compass Agent", id: "chat") {
            ChatView()
                .environmentObject(container)
        }
        .windowStyle(.titleBar)
        .windowResizability(.contentMinSize)
        .defaultSize(width: 980, height: 760)
    }
}
