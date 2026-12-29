@testable import CompassAgent
import CoreImage
import Foundation
import Testing

struct VisionTests {
    static func sample() throws -> VisualInput {
        let image = CIImage(color: .red).cropped(to: CGRect(x: 0, y: 0, width: 256, height: 128))
        return try VisualInput(#require(CIContext(options: [.useSoftwareRenderer: true]).createCGImage(image, from: image.extent)))
    }

    // spec: SPEC-039-AC1
    @Test func normalize() throws {
        let sample = try Self.sample()
        #expect(try VisualInput(data: sample.png).width == 256)
        #expect(throws: Error.self) { try VisualInput(data: Data()) }
    }

    // spec: SPEC-039-AC2
    @Test func typedInput() throws {
        var user = ChatMessage(role: .user, content: "Describe")
        user.visual = try Self.sample()
        #expect(MLXMessageMapper.upstreamMessages(from: [user]).first?.images.count == 1)
    }

    // spec: SPEC-039-AC4
    @Test func missingVision() {
        #expect(throws: Error.self) { try VisualInput.validateWeights(in: FileManager.default.temporaryDirectory) }
    }

    // spec: SPEC-039-AC3
    // spec: SPEC-043-AC1
    @Test func authorizeEachCapture() async throws {
        let sample = try Self.sample()
        let registry = ToolRegistry(tools: [ScreenshotTool { sample }])
        let approval = ApprovalController()
        let executor = ToolExecutor(
            registry: registry,
            approval: approval,
            containment: PathContainment(workspaceRoot: FileManager.default.temporaryDirectory)
        )
        let call = ToolCall(id: "one", name: "take_screenshot", arguments: .object([:]))
        let signal = AgentSignal()
        #expect(await executor.execute(call, signal: signal).isError)
        await approval.setHandler { $0.sensitive }
        #expect(await executor.execute(call, signal: signal).visual == sample)
        await approval.setHandler(nil)
        #expect(await executor.execute(call, signal: signal).isError)
    }

    // spec: SPEC-043-AC2
    @Test func region() {
        let bounds = CGRect(x: 0, y: 0, width: 500, height: 400)
        #expect(ScreenshotTool.region("0,0,500,400", within: bounds) == bounds)
        #expect(ScreenshotTool.region("0,0,501,400", within: bounds) == nil)
    }

    // spec: SPEC-043-AC3
    @Test func ephemeral() throws {
        var message = ChatMessage(role: .tool)
        message.visual = try Self.sample()
        let stored = try JSONEncoder().encode(message)
        #expect(try JSONDecoder().decode(ChatMessage.self, from: stored).visual == nil)
        #expect(MLXMessageMapper.upstreamMessages(from: [message]).last?.images.count == 1)
    }
}
