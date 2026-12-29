import SwiftUI
import UniformTypeIdentifiers

struct AttachmentControl: View {
    @ObservedObject var model: ChatViewModel
    @State private var choosing = false

    var body: some View {
        HStack {
            Menu {
                Button("Choose Image…") { choosing = true }
                Button("Paste Image") {
                    let board = NSPasteboard.general
                    model.attach(data: board.data(forType: .png) ?? board.data(forType: .tiff) ?? Data())
                }
                .keyboardShortcut("v", modifiers: [.command, .shift])
            } label: {
                Image(systemName: "paperclip")
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .accessibilityLabel("Attach image")
            .fileImporter(isPresented: $choosing, allowedContentTypes: [.png, .jpeg, .heic, .tiff]) { result in
                if case let .success(url) = result { model.attach(file: url) }
            }
            if let visual = model.attachment, let image = NSImage(data: visual.png) {
                Image(nsImage: image).resizable().scaledToFit().frame(width: 65, height: 50)
                Button("Remove image", systemImage: "xmark.circle") { model.attachment = nil }
                    .labelStyle(.iconOnly)
            }
        }
        .disabled(model.isSending)
    }
}

extension ChatViewModel {
    func acceptDrop(_ urls: [URL], at location: CGPoint) -> Bool {
        guard urls.count == 1, let file = urls.first, !isSending else { return false }
        attach(file: file)
        return errorMessage == nil
    }

    func attach(file url: URL) {
        do {
            guard url.isFileURL else { throw CocoaError(.fileReadUnsupportedScheme) }
            let access = url.startAccessingSecurityScopedResource()
            defer { if access { url.stopAccessingSecurityScopedResource() } }
            guard try url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true else {
                throw CocoaError(.fileReadUnsupportedScheme)
            }
            let handle = try FileHandle(forReadingFrom: url)
            defer { try? handle.close() }
            try attach(data: handle.read(upToCount: 16 * 1024 * 1024 + 1) ?? Data())
        } catch { errorMessage = error.localizedDescription }
    }

    func attach(data: Data) {
        do {
            attachment = try VisualInput(data: data)
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
