import Foundation

// MARK: - JSON value and schema

/// Minimal JSON value used for tool arguments. Same type drives schema validation and model-facing schemas.
enum JSONValue: Codable, Sendable, Equatable {
    case null
    case bool(Bool)
    case int(Int)
    case double(Double)
    case string(String)
    case array([JSONValue])
    case object([String: JSONValue])

    var stringValue: String? {
        if case .string(let value) = self { return value }
        return nil
    }

    var intValue: Int? {
        switch self {
        case .int(let value): return value
        case .double(let value) where value.rounded() == value: return Int(value)
        default: return nil
        }
    }

    var objectValue: [String: JSONValue]? {
        if case .object(let value) = self { return value }
        return nil
    }
}

struct JSONSchema: Codable, Sendable, Equatable {
    var type: String = "object"
    var properties: [String: Property] = [:]
    var required: [String] = []
    var additionalProperties: Bool = false

    struct Property: Codable, Sendable, Equatable {
        var type: String
        var description: String
        var enumValues: [String]? = nil
    }
}

// MARK: - Permission tiers

enum PermissionTier: String, Codable, Sendable, Comparable {
    case readOnly
    case workspaceWrite
    case shell

    private var rank: Int {
        switch self {
        case .readOnly: 0
        case .workspaceWrite: 1
        case .shell: 2
        }
    }

    static func < (lhs: PermissionTier, rhs: PermissionTier) -> Bool {
        lhs.rank < rhs.rank
    }
}

// MARK: - Conversation records

enum MessageRole: String, Codable, Sendable {
    case user
    case assistant
    case tool
}

struct ToolCall: Codable, Sendable, Equatable {
    let id: String
    let name: String
    let arguments: JSONValue
}

struct ToolResult: Codable, Sendable, Equatable {
    let toolCallID: String
    let toolName: String
    let content: String
    let isError: Bool
}

struct ChatMessage: Identifiable, Codable, Sendable, Equatable {
    let id: UUID
    let role: MessageRole
    var content: String
    var toolCalls: [ToolCall]
    var toolResult: ToolResult?
    let createdAt: Date

    init(
        id: UUID = UUID(),
        role: MessageRole,
        content: String = "",
        toolCalls: [ToolCall] = [],
        toolResult: ToolResult? = nil,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.role = role
        self.content = content
        self.toolCalls = toolCalls
        self.toolResult = toolResult
        self.createdAt = createdAt
    }
}

// MARK: - Token usage

struct TokenUsage: Codable, Sendable, Equatable {
    var inputTokens: Int = 0
    var outputTokens: Int = 0
}

// MARK: - Cooperative cancellation

/// Actor-backed cancellation flag; avoids `@unchecked Sendable` and works across Swift 6 boundaries.
actor CancellationFlag {
    private var cancelled = false

    var isCancelled: Bool { cancelled }

    func cancel() { cancelled = true }
    func reset() { cancelled = false }
}

struct AgentSignal: Sendable {
    let flag: CancellationFlag

    init(flag: CancellationFlag = CancellationFlag()) {
        self.flag = flag
    }

    var isCancelled: Bool {
        get async { await flag.isCancelled }
    }

    func cancel() async {
        await flag.cancel()
    }
}
