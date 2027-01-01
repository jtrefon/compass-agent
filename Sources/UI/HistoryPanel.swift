import SwiftUI

struct HistoryPanel: View {
    @ObservedObject var model: ChatViewModel
    @State private var removing: ConversationStore.Row?

    @State private var pinned = ""
    var body: some View {
        VStack {
            Button("New Chat", systemImage: "square.and.pencil") { model.newChat() }
            Text("Context ≈ \(model.contextUsage) / \(TurnContext.capacity)").font(.caption)
            if let history = model.history {
                let rules = ProjectRules(root: history.root)
                DisclosureGroup("Pinned instructions") {
                    TextField("Workspace rules", text: $pinned, axis: .vertical)
                        .lineLimit(1 ... 5)
                    Button("Save rules") {
                        do { try rules.pin(pinned) } catch { model.errorMessage = error.localizedDescription }
                    }
                }
                .onAppear { pinned = (try? rules.pinned()) ?? "" }
            }
            if model.rows.isEmpty { Text("No saved chats").foregroundStyle(.secondary) }
            List(model.rows) { row in
                HStack {
                    Button { Task { await model.open(row.id) } } label: {
                        VStack(alignment: .leading) {
                            Text(row.title).lineLimit(1)
                            Text(row.updated, style: .relative).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    Spacer()
                    Button("Delete", systemImage: "trash") { removing = row }.labelStyle(.iconOnly)
                }
                .buttonStyle(.plain)
            }
        }
        .disabled(model.isSending)
        .padding()
        .frame(width: 230)
        .confirmationDialog("Delete this conversation?", isPresented: Binding(
            get: { removing != nil }, set: { if !$0 { removing = nil } }
        ), presenting: removing) { row in
            Button("Delete", role: .destructive) { Task { await model.remove(row.id) } }
        }
    }
}

extension ChatViewModel {
    var contextUsage: Int {
        let context = messages.reversed().compactMap(\.context).first ?? TurnContext(rules: [])
        return TurnContext.estimate(context.assembled(messages))
    }

    func newChat() {
        guard !isSending, !loading else { return }
        live.exit()
        voice.cancel()
        history?.reset()
        messages = []
        attachment = nil
    }

    func open(_ id: UUID? = nil) async {
        guard let history, !loading, !isSending else {
            errorMessage = "Wait for the current turn to finish."
            return
        }
        live.exit()
        voice.cancel()
        loading = true
        defer { loading = false }
        do {
            rows = try await history.rows()
            messages = try await history.restore(id)
            attachment = nil
        } catch { errorMessage = error.localizedDescription }
    }

    func remove(_ id: UUID) async {
        guard let history, !loading, !isSending else { return }
        live.exit()
        voice.cancel()
        loading = true
        defer { loading = false }
        do {
            try await history.delete(id)
            if history.current == nil { messages = [] }
            rows = try await history.rows()
        } catch { errorMessage = error.localizedDescription }
    }
}
