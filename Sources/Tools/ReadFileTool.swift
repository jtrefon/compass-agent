import CryptoKit
import Darwin
import Foundation
import Synchronization

/// Reference implementation of the `Tool` contract: bounded, line-range file reads inside the workspace.
final class ReadFileTool: Tool {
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

    private let cache = Mutex<ToolResultPayload?>(nil)
    private let containment: PathContainment

    init(workspaceRoot: URL) {
        self.containment = PathContainment(workspaceRoot: workspaceRoot)
    }

    func run(arguments: [String: JSONValue], signal: AgentSignal) async throws -> ToolResultPayload {
        guard let rawPath = arguments["path"]?.stringValue else {
            return .failure("Missing 'path'.")
        }
        let url: URL
        do {
            _ = try containment.resolve(rawPath)
            // Open the requested path without following links introduced during approval.
            url = containment.workspaceRoot.appendingPathComponent(rawPath)
        } catch {
            return .failure(String(describing: error))
        }

        let start = max(1, arguments["start_line"]?.intValue ?? 1)
        let end = arguments["end_line"]?.intValue ?? Int.max
        guard start <= end else { return .failure("Invalid line range.") }
        guard await !signal.isCancelled, !Task.isCancelled else { throw ToolError.cancelled }
        guard let handle = PathContainment.regularFile(url) else {
            return .failure("File not found or unreadable: \(rawPath). Expected a regular file.")
        }
        defer { try? handle.close() }
        let path = containment.relativePath(for: url)
        return try await read(handle, path: path, range: start ... end, signal: signal)
    }

    private func read(
        _ handle: FileHandle, path: String, range: ClosedRange<Int>, signal: AgentSignal
    ) async throws -> ToolResultPayload {
        let limit = ToolResultPayload.failure("Read limit reached (1 MiB scan, 64 KiB result). Request a smaller range.")
        var remaining = 1024 * 1024
        var line = 1
        var selected = Data()
        while true {
            guard await !signal.isCancelled, !Task.isCancelled else { throw ToolError.cancelled }
            guard let chunk = try handle.read(upToCount: min(16384, remaining + 1)), !chunk.isEmpty else { break }
            for byte in chunk {
                guard remaining > 0 else { return limit }
                remaining -= 1
                if byte == 10, line == range.upperBound {
                    return result(selected, path: path, start: range.lowerBound, end: line)
                }
                if line >= range.lowerBound {
                    guard selected.count < 65536 else { return limit }
                    selected.append(byte)
                }
                if byte == 10 { line += 1 }
            }
        }
        return result(selected, path: path, start: range.lowerBound, end: line)
    }

    private func result(_ data: Data, path: String, start: Int, end: Int) -> ToolResultPayload {
        guard start <= end else { return .failure("Invalid line range.") }
        let header = "\(path):\(start)-\(end)\n"
        guard header.utf8.count + data.count <= 65536 else { return .failure("Request a smaller range.") }
        let hash = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        let fact = ReadFact(path: path, hash: hash, lines: start ... end)
        if var hit = cache.withLock({ $0 }), hit.fact == fact {
            hit.cached = true
            return hit
        }
        guard let text = String(data: data, encoding: .utf8) else { return .failure("File is not UTF-8 text: \(path)") }
        let result = ToolResultPayload(content: header + text, isError: false, fact: fact)
        cache.withLock { $0 = result }
        return result
    }
}
