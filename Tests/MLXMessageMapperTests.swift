@testable import CompassAgent
import Foundation
import MLXLMCommon
import Testing

@Suite("MLXMessageMapper")
struct MLXMessageMapperTests {
    @Test("maps domain messages to upstream chat messages")
    func mapsChatMessages() {
        let call = ToolCall(id: "c1", name: "read", arguments: .object(["path": .string("a.txt")]))
        let messages = [
            ChatMessage(role: .user, content: "hello"),
            ChatMessage(role: .assistant, content: "reading", toolCalls: [call]),
            ChatMessage(
                role: .tool,
                content: "",
                toolResult: ToolResult(toolCallID: "c1", toolName: "read", content: "data", isError: false)
            ),
            ChatMessage(role: .tool, content: "raw tool text"),
            ChatMessage(role: .assistant, content: "final")
        ]

        let mapped = MLXMessageMapper.upstreamMessages(from: messages)

        #expect(mapped.count == 5)
        #expect(mapped[0].role == .user)
        #expect(mapped[0].content == "hello")
        #expect(mapped[1].role == .assistant)
        #expect(mapped[1].content == "reading")
        #expect(mapped[1].tool != nil)
        #expect(mapped[2].role == .tool)
        #expect(mapped[2].content == "data")
        #expect(mapped[2].tool != nil)
        #expect(mapped[3].role == .tool)
        #expect(mapped[3].content == "raw tool text")
        #expect(mapped[4].role == .assistant)
        #expect(mapped[4].content == "final")
        #expect(mapped[4].tool == nil)
    }

    @Test("falls back to null for values JSON cannot encode")
    func unencodableValueFallsBackToNull() {
        #expect(MLXMessageMapper.upstreamValue(from: .double(.nan)) == .null)
        #expect(MLXMessageMapper.value(from: .double(.nan)) == .null)
    }

    @Test("round-trips every domain JSON value case")
    func roundTripsValues() {
        let values: [CompassAgent.JSONValue] = [
            .null,
            .bool(true),
            .int(42),
            .double(3.5),
            .string("text"),
            .array([.int(1), .string("two")]),
            .object(["a": .int(1), "nested": .object(["b": .string("c")])])
        ]

        for value in values {
            let upstream = MLXMessageMapper.upstreamValue(from: value)
            let back = MLXMessageMapper.value(from: upstream)
            #expect(back == value)
        }

        let upstreamCases: [MLXLMCommon.JSONValue] = [
            .null, .bool(false), .int(7), .double(1.25), .string("s"), .array([.int(1)]), .object(["k": .string("v")])
        ]
        for value in upstreamCases {
            let roundTripped = MLXMessageMapper.upstreamValue(from: MLXMessageMapper.value(from: value))
            #expect(roundTripped == value)
        }
    }

    @Test("converts tool definitions into upstream tool specs")
    func convertsToolSpecs() {
        let definition = ToolDefinition(
            name: "read",
            description: "Read a text file",
            schema: JSONSchema(
                properties: [
                    "path": .init(type: "string", description: "Relative path"),
                    "mode": .init(type: "string", description: "Mode", enumValues: ["lines", "bytes"])
                ],
                required: ["path"]
            ),
            tier: .readOnly
        )

        let specs = MLXMessageMapper.upstreamToolSpecs(from: [definition])

        #expect(specs.count == 1)
        let spec = specs[0]
        #expect(spec["type"] as? String == "function")
        guard let function = spec["function"] as? [String: any Sendable] else {
            Issue.record("missing function object")
            return
        }
        #expect(function["name"] as? String == "read")
        #expect(function["description"] as? String == "Read a text file")
        guard let parameters = function["parameters"] as? [String: any Sendable] else {
            Issue.record("missing parameters object")
            return
        }
        #expect(parameters["type"] as? String == "object")
        #expect(parameters["required"] as? [String] == ["path"])
        #expect(parameters["additionalProperties"] as? Bool == false)
        guard let properties = parameters["properties"] as? [String: any Sendable] else {
            Issue.record("missing properties object")
            return
        }
        guard let pathProperty = properties["path"] as? [String: any Sendable] else {
            Issue.record("missing path property")
            return
        }
        #expect(pathProperty["type"] as? String == "string")
        #expect(pathProperty["description"] as? String == "Relative path")
        guard let modeProperty = properties["mode"] as? [String: any Sendable] else {
            Issue.record("missing mode property")
            return
        }
        #expect(modeProperty["enum"] as? [String] == ["lines", "bytes"])
    }

    @Test("converts tool calls in both directions")
    func convertsToolCalls() {
        let ours = ToolCall(id: "call-7", name: "read", arguments: .object(["path": .string("a.txt"), "line": .int(3)]))
        let upstream = MLXMessageMapper.upstreamToolCall(from: ours)
        #expect(upstream.id == "call-7")
        #expect(upstream.function.name == "read")
        #expect(upstream.function.arguments["path"] == .string("a.txt"))
        #expect(upstream.function.arguments["line"] == .int(3))

        let back = MLXMessageMapper.toolCall(from: upstream)
        #expect(back == ours)

        let anon = MLXLMCommon.ToolCall(function: .init(name: "read", arguments: ["path": .string("b.txt")]), id: nil)
        let generated = MLXMessageMapper.toolCall(from: anon)
        #expect(generated.name == "read")
        #expect(!generated.id.isEmpty)
        #expect(generated.arguments == .object(["path": .string("b.txt")]))
    }
}
