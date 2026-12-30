import CoreImage
import Foundation
import MLXLMCommon

/// Pure conversions between Compass Agent domain types and upstream `MLXLMCommon` types.
enum MLXMessageMapper {
    static func upstreamMessages(from messages: [ChatMessage]) -> [Chat.Message] {
        messages.flatMap { message -> [Chat.Message] in
            let images: [UserInput.Image] = message.visual.flatMap { CIImage(data: $0.png) }.map { [.ciImage($0)] } ?? []
            switch message.role {
            case .user:
                return [.user(message.content, images: images)]
            case .assistant:
                let calls = message.toolCalls.map(upstreamToolCall(from:))
                return [.assistant(message.content, toolCalls: calls.isEmpty ? nil : calls)]
            case .tool:
                let result = message.toolResult
                let tool = Chat.Message.tool(
                    result?.content ?? message.content,
                    id: result?.toolCallID,
                    name: result?.toolName
                )
                return images.isEmpty ? [tool] : [tool, .user("Screenshot observation", images: images)]
            }
        }
    }

    static func upstreamToolSpecs(from tools: [ToolDefinition]) -> [MLXLMCommon.ToolSpec] {
        tools.map { tool in
            let function: [String: any Sendable] = [
                "name": tool.name,
                "description": tool.description,
                "parameters": upstreamSchema(from: tool.schema)
            ]
            return [
                "type": "function",
                "function": function
            ] as MLXLMCommon.ToolSpec
        }
    }

    static func upstreamSchema(from schema: JSONSchema) -> [String: any Sendable] {
        var properties: [String: any Sendable] = [:]
        for (name, property) in schema.properties {
            var definition: [String: any Sendable] = [
                "type": property.type,
                "description": property.description
            ]
            if let enumValues = property.enumValues {
                definition["enum"] = enumValues
            }
            properties[name] = definition
        }
        return [
            "type": "object",
            "properties": properties,
            "required": schema.required,
            "additionalProperties": schema.additionalProperties
        ] as [String: any Sendable]
    }

    static func upstreamToolCall(from call: ToolCall) -> MLXLMCommon.ToolCall {
        let arguments: [String: MLXLMCommon.JSONValue] = if case let .object(object) = call.arguments {
            object.mapValues(upstreamValue(from:))
        } else {
            [:]
        }
        return MLXLMCommon.ToolCall(
            function: .init(name: call.name, arguments: arguments),
            id: call.id
        )
    }

    static func toolCall(from call: MLXLMCommon.ToolCall) -> ToolCall {
        let arguments = call.function.arguments.mapValues(value(from:))
        return ToolCall(
            id: call.id ?? UUID().uuidString,
            name: call.function.name,
            arguments: .object(arguments)
        )
    }

    static func upstreamValue(from value: JSONValue) -> MLXLMCommon.JSONValue {
        transcode(value, as: MLXLMCommon.JSONValue.self) ?? .null
    }

    static func value(from value: MLXLMCommon.JSONValue) -> JSONValue {
        transcode(value, as: JSONValue.self) ?? .null
    }

    /// Both JSON value types share the same Codable JSON representation, so bridging is a typed transcode.
    private static func transcode<Output: Codable>(_ value: some Codable, as _: Output.Type) -> Output? {
        guard let data = try? JSONEncoder().encode(value) else { return nil }
        return try? JSONDecoder().decode(Output.self, from: data)
    }
}
