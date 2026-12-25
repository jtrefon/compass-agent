import Foundation

/// Reference implementation of the `Tool` contract: bounded, line-range file reads inside the workspace.
struct ReadFileTool: Tool {
    static let name = "read"
    static let description = "Read a text file inside the workspace, optionally by line range."
    static let tier: PermissionTier = .readOnly
    static let timeout: Duration = .seconds(10)

    static let schema = JSONSchema(
        properties: [
            "path": .init(type: "string", description: "Workspace-relative file path."),
            "start_line": .init(type: "integer", description: "Optional 1-based first line."),
            "end_line": .init(type: "integer", description: "Optional 1-based last line (inclusive).")
        ],
        required: ["path"],
        additionalProperties: false
    )

    private let containment: PathContainment

    init(workspaceRoot: URL) {
        self.containment = PathContainment(workspaceRoot: workspaceRoot)
    }

    func run(arguments: [String: JSONValue], signal _: AgentSignal) async throws -> ToolResultPayload {
        guard let rawPath = arguments["path"]?.stringValue else {
            return .failure("Missing 'path'.")
        }
        let url: URL
        do {
            url = try containment.resolve(rawPath)
        } catch {
            return .failure(String(describing: error))
        }

        guard let data = try? Data(contentsOf: url) else {
            return .failure("File not found or unreadable: \(rawPath)")
        }
        guard let text = String(data: data, encoding: .utf8) else {
            return .failure("File is not UTF-8 text: \(rawPath)")
        }

        let lines = text.split(separator: "\n", omittingEmptySubsequences: false)
        let start = max(1, arguments["start_line"]?.intValue ?? 1)
        let end = min(lines.count, arguments["end_line"]?.intValue ?? lines.count)
        guard start <= end else { return .failure("Invalid line range.") }

        let slice = lines[(start - 1) ..< end].map(String.init).joined(separator: "\n")
        return .success("\(containment.relativePath(for: url)):\(start)-\(end)\n\(slice)")
    }
}
