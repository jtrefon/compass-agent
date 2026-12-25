import Foundation

/// Single choke point for schema validation, path containment, approval, timeout, and result formatting.
actor ToolExecutor {
    private let registry: ToolRegistry
    private let approval: ApprovalController
    private let containment: PathContainment

    init(registry: ToolRegistry, approval: ApprovalController, containment: PathContainment) {
        self.registry = registry
        self.approval = approval
        self.containment = containment
    }

    func execute(_ call: ToolCall, signal: AgentSignal) async -> ToolResult {
        do {
            guard await !(signal.isCancelled) else { throw ToolError.cancelled }
            guard let tool = await registry.tool(named: call.name) else {
                throw ToolError.invalidArguments("unknown tool '\(call.name)'")
            }

            let type = type(of: tool)
            let arguments = try validate(call.arguments, against: type.schema)

            // Every tool that accepts a `path` argument goes through the single containment check.
            if let rawPath = arguments["path"]?.stringValue {
                _ = try containment.resolve(rawPath)
            }

            let approved = await approval.authorize(
                ApprovalRequest(
                    toolName: type.name,
                    tier: type.tier,
                    summary: "\(type.name)(\(arguments))"
                )
            )
            guard approved else {
                return ToolResult(
                    toolCallID: call.id,
                    toolName: call.name,
                    content: "Rejected by user.",
                    isError: true
                )
            }

            let payload = try await runWithTimeout(type.timeout) {
                try await tool.run(arguments: arguments, signal: signal)
            }
            return ToolResult(
                toolCallID: call.id,
                toolName: call.name,
                content: payload.content,
                isError: payload.isError
            )
        } catch {
            return ToolResult(
                toolCallID: call.id,
                toolName: call.name,
                content: error.localizedDescription,
                isError: true
            )
        }
    }

    // MARK: - Validation and timeout

    private func validate(_ value: JSONValue, against schema: JSONSchema) throws -> [String: JSONValue] {
        guard case let .object(arguments) = value else {
            throw ToolError.invalidArguments("expected JSON object")
        }
        for key in schema.required where arguments[key] == nil {
            throw ToolError.invalidArguments("missing required field '\(key)'")
        }
        guard schema.additionalProperties == false else { return arguments }
        for key in arguments.keys where schema.properties[key] == nil {
            throw ToolError.invalidArguments("unexpected field '\(key)'")
        }
        for (key, property) in schema.properties {
            guard let arg = arguments[key], arg != .null else { continue }
            try validateType(arg, key: key, property: property)
        }
        return arguments
    }

    private func validateType(_ value: JSONValue, key: String, property: JSONSchema.Property) throws {
        let matches: Bool = switch property.type {
        case "string": value.stringValue != nil
        case "integer": value.intValue != nil
        case "number":
            switch value {
            case .int, .double: true
            default: false
            }
        case "boolean":
            if case .bool = value { true } else { false }
        case "array":
            if case .array = value { true } else { false }
        default: true
        }
        guard matches else {
            throw ToolError.invalidArguments("'\(key)' must be \(property.type)")
        }
    }

    private func runWithTimeout(
        _ duration: Duration,
        operation: @escaping @Sendable () async throws -> ToolResultPayload
    ) async throws -> ToolResultPayload {
        try await withThrowingTaskGroup(of: ToolResultPayload.self) { group in
            group.addTask { try await operation() }
            group.addTask {
                try await Task.sleep(for: duration)
                throw ToolError.timedOut(duration)
            }
            guard let result = try await group.next() else {
                group.cancelAll()
                throw ToolError.executionFailed("tool produced no result")
            }
            group.cancelAll()
            return result
        }
    }
}
