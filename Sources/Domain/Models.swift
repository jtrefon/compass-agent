import Foundation

// MARK: - JSON value and schema

/// Minimal JSON value used for tool arguments. Same type drives schema validation and model-facing schemas.
enum JSONValue: Sendable, Equatable {
    case null
    case bool(Bool)
    case int(Int)
    case double(Double)
    case string(String)
    case array([JSONValue])
    case object([String: JSONValue])

    var stringValue: String? {
        if case let .string(value) = self { return value }
        return nil
    }

    var intValue: Int? {
        switch self {
        case let .int(value): value
        case let .double(value): Int(exactly: value)
        default: nil
        }
    }

    var objectValue: [String: JSONValue]? {
        if case let .object(value) = self { return value }
        return nil
    }
}

extension JSONValue: Codable {
    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() {
            self = .null
        } else if let value = try? container.decode(Bool.self) {
            self = .bool(value)
        } else if let value = try? container.decode(Int.self) {
            self = .int(value)
        } else if let value = try? container.decode(Double.self) {
            self = .double(value)
        } else if let value = try? container.decode(String.self) {
            self = .string(value)
        } else if let value = try? container.decode([JSONValue].self) {
            self = .array(value)
        } else {
            self = try .object(container.decode([String: JSONValue].self))
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .null: try container.encodeNil()
        case let .bool(value): try container.encode(value)
        case let .int(value): try container.encode(value)
        case let .double(value): try container.encode(value)
        case let .string(value): try container.encode(value)
        case let .array(value): try container.encode(value)
        case let .object(value): try container.encode(value)
        }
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
        var enumValues: [String]?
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
    var visual: VisualInput?
    var fact: ReadFact?
    var matches: [ReadFact] = []
    var cached = false
    enum CodingKeys: CodingKey { case toolCallID, toolName, content, isError, fact }
}

struct ChatMessage: Identifiable, Codable, Sendable, Equatable {
    let id: UUID
    let role: MessageRole
    var content: String
    var toolCalls: [ToolCall]
    var toolResult: ToolResult?
    var visual: VisualInput?
    var context: TurnContext?
    enum CodingKeys: CodingKey { case id, role, content, toolCalls, toolResult, reasoning, isIncomplete, createdAt, context }
    var reasoning: String?
    var isIncomplete: Bool?
    let createdAt: Date

    init(
        id: UUID = UUID(),
        role: MessageRole,
        content: String = "",
        toolCalls: [ToolCall] = [],
        toolResult: ToolResult? = nil,
        reasoning: String? = nil,
        isIncomplete: Bool? = nil,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.role = role
        self.content = content
        self.toolCalls = toolCalls
        self.toolResult = toolResult
        self.reasoning = reasoning
        self.isIncomplete = isIncomplete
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
