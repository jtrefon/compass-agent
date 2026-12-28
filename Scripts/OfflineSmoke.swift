@testable import CompassAgent
import Foundation

/// Run only through offline-smoke.sh against the built Debug app and cached weights.
@main
struct OfflineSmoke {
    @MainActor static func main() async throws {
        let probe = open(CommandLine.arguments[1], O_RDONLY)
        guard probe == -1, errno == EPERM else { throw CocoaError(.fileReadNoPermission) }
        guard try !PromptCatalog.load().isEmpty else { throw CocoaError(.fileNoSuchFile) }
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        try "Codeword: ORBIT327".write(to: root.appendingPathComponent("Guide.md"), atomically: true, encoding: .utf8)
        let app = AppContainer(workspaceRoot: root)
        let prompt = "Call read with path Guide.md. Then answer with the exact codeword and filename from the result."
        let history = try await app.loop.run(messages: [.init(role: .user, content: prompt)], signal: AgentSignal())
        guard history.contains(where: { $0.toolResult?.content.contains("ORBIT327") == true }),
              let last = history.last, last.role == .assistant,
              last.content.contains("ORBIT327"), last.content.contains("Guide.md")
        else { throw CocoaError(.fileReadCorruptFile) }
        print("Offline workspace answer verified.")
    }
}
