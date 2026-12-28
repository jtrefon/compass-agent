import SwiftUI
import UniformTypeIdentifiers

struct WorkspacePicker: View {
    @ObservedObject var container: AppContainer
    @Binding var choosingFolder: Bool

    var body: some View {
        Menu {
            Button("Choose Folder…") { choosingFolder = true }
                .keyboardShortcut("o")
            ForEach(container.recentWorkspaces, id: \.path) { url in
                Button(url.path) { select(url) }
                    .disabled(!AppContainer.available(url))
            }
        } label: {
            Label(container.workspaceName, systemImage: "folder")
                .font(DesignTokens.Typography.caption)
                .lineLimit(1)
                .truncationMode(.middle)
        }
        .menuStyle(.borderlessButton)
        .frame(maxWidth: 200)
        .help(container.workspaceRoot?.path ?? "Choose a workspace folder")
        .fileImporter(isPresented: $choosingFolder, allowedContentTypes: [.folder]) { result in
            if case let .success(url) = result { select(url) }
        }
    }

    func select(_ url: URL) {
        if !container.selectWorkspace(url) {
            container.chatViewModel.errorMessage = "Choose an available, non-sensitive folder after the current turn."
        }
    }
}
