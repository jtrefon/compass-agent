import Foundation

struct ListFilesTool: Tool {
    static let name = "list"
    static let description = "List workspace entries. Omit path for root. Pass the next offset for another page."
    static let tier: PermissionTier = .readOnly
    static let timeout: Duration = .seconds(5)
    static let schema = JSONSchema(properties: [
        "path": .init(type: "string", description: "Relative directory, default ."),
        "offset": .init(type: "integer", description: "Zero-based start, default 0")
    ])

    let workspaceRoot: URL

    func run(arguments: [String: JSONValue], signal: AgentSignal) async throws -> ToolResultPayload {
        let paths = PathContainment(workspaceRoot: workspaceRoot)
        let directory = try paths.resolve(arguments["path"]?.stringValue ?? ".")
        let offset = arguments["offset"]?.intValue ?? 0
        guard offset >= 0 else { return .failure("Expected a nonnegative offset.") }
        let keys: Set<URLResourceKey> = [.isDirectoryKey, .isSymbolicLinkKey, .isRegularFileKey]
        let children = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: Array(keys))
        var entries: [String] = []
        for child in children {
            guard await !signal.isCancelled, !Task.isCancelled else { throw ToolError.cancelled }
            let name = child.lastPathComponent
            guard !WorkspacePolicy.ignored.contains(name), !WorkspacePolicy.protected(name),
                  let info = try? child.resourceValues(forKeys: keys), info.isSymbolicLink != true,
                  info.isDirectory == true || info.isRegularFile == true else { continue }
            entries.append(paths.relativePath(for: child) + (info.isDirectory == true ? "/" : ""))
        }
        let page = entries.sorted().dropFirst(offset).prefix(50)
        var lines = Array(page)
        if lines.isEmpty { return .success("No entries.") }
        if offset + page.count < entries.count { lines.append("Next offset=\(offset + page.count)") }
        return .success(lines.joined(separator: "\n"))
    }
}
