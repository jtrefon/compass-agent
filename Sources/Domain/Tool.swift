import Foundation

/// Tool contract. Schema and permission tier are declared once on the type and consumed by both
/// the model-facing tool definitions and runtime argument validation.
protocol Tool: Sendable {
    static var name: String { get }
    static var description: String { get }
    static var tier: PermissionTier { get }
    static var schema: JSONSchema { get }
    static var timeout: Duration { get }

    func run(arguments: [String: JSONValue], signal: AgentSignal) async throws -> ToolResultPayload
}

struct ToolResultPayload: Sendable, Equatable {
    let content: String
    let isError: Bool
    var visual: VisualInput?
    var fact: ReadFact?
    var matches: [ReadFact] = []
    var cached = false

    static func success(_ content: String) -> ToolResultPayload {
        ToolResultPayload(content: content, isError: false)
    }

    static func failure(_ content: String) -> ToolResultPayload {
        ToolResultPayload(content: content, isError: true)
    }
}

struct ToolDefinition: Codable, Sendable, Equatable {
    let name: String
    let description: String
    let schema: JSONSchema
    let tier: PermissionTier
}

enum ToolError: Error, LocalizedError, Sendable {
    case invalidArguments(String)
    case pathEscapesWorkspace(String)
    case timedOut(Duration)
    case cancelled
    case executionFailed(String)

    var errorDescription: String? {
        switch self {
        case let .invalidArguments(detail): "Invalid tool arguments: \(detail)"
        case let .pathEscapesWorkspace(path): "Path escapes workspace: \(path)"
        case let .timedOut(duration): "Tool timed out after \(duration)"
        case .cancelled: "Tool cancelled"
        case let .executionFailed(detail): "Tool failed: \(detail)"
        }
    }
}
