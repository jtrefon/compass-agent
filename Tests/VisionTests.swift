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
        await approval.setHandler { _ in false }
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

extension VisionTests {
    // spec: SPEC-043-AC2
    @MainActor @Test func chooseTarget() throws {
        let frame = CGRect(x: 0, y: 0, width: 2560, height: 1440)
        let full = ScreenSelection.configuration(bounds: frame, rect: nil)
        #expect(full.width == 1280 && full.height == 720 && !full.showsCursor)
        let crop = CGRect(x: 150, y: 200, width: 300, height: 100)
        let partial = ScreenSelection.configuration(bounds: frame, rect: crop)
        #expect(partial.width == 600 && partial.sourceRect == crop)
        let picker = ScreenSelection(labels: ["Display", "Window"])
        let displays = [CGSize(width: 800, height: 600)]
        #expect(throws: Error.self) { try picker.selection(displays: displays) }
        picker.menu.selectItem(at: 1)
        #expect(try picker.selection(displays: displays).1 == nil)
        picker.region.stringValue = "10,20,30,40"
        #expect(try picker.selection(displays: displays).1?.width == 30)
        picker.menu.selectItem(at: 2)
        #expect(throws: Error.self) { try picker.selection(displays: displays) }
    }

    // spec: SPEC-039-AC1
    @MainActor @Test func attachAndRemove() throws {
        let model = AppContainer(provider: PassiveProvider()).chatViewModel
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: file) }
        let sample = try Self.sample()
        try sample.png.write(to: file)
        #expect(!model.acceptDrop([], at: .zero))
        #expect(model.acceptDrop([file], at: .zero))
        #expect(model.attachment?.width == 256)
        model.attachment = nil
        model.attach(data: Data())
        #expect(model.attachment == nil && model.errorMessage != nil)
        model.attach(file: file.deletingLastPathComponent())
        #expect(model.attachment == nil)
        model.attach(data: sample.png)
        model.send("")
        #expect(model.messages.first?.visual != nil && model.attachment == nil)
        model.stop()
    }

    // spec: SPEC-039-AC4
    @Test func weightsIndex() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("model.safetensors.index.json")
        try Data(#"{"weight_map":{}}"#.utf8).write(to: file)
        #expect(throws: Error.self) { try VisualInput.validateWeights(in: folder) }
        try Data(#"{"weight_map":{"vision_tower.layer":"model.safetensors"}}"#.utf8).write(to: file)
        try Data([1]).write(to: folder.appendingPathComponent("model.safetensors"))
        try VisualInput.validateWeights(in: folder)
    }
}

extension VisionTests {
    // spec: SPEC-043-AC1
    @Test func targetCannotBeSuppliedByModel() async throws {
        let sample = try Self.sample()
        let registry = ToolRegistry(tools: [ScreenshotTool { sample }])
        let approval = ApprovalController { _ in
            Issue.record("Invalid scope must fail before approval")
            return true
        }
        let executor = ToolExecutor(
            registry: registry,
            approval: approval,
            containment: PathContainment(workspaceRoot: FileManager.default.temporaryDirectory)
        )
        let call = ToolCall(id: "scope", name: "take_screenshot", arguments: .object(["display": .int(1)]))
        let result = await executor.execute(call, signal: AgentSignal())
        #expect(result.isError && result.visual == nil)
    }

    // spec: SPEC-039-AC2
    @Test func validVisionGraphRequired() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: directory) }
        let index = directory.appendingPathComponent("model.safetensors.index.json")
        try Data(#"{"weight_map":{"vision_tower.layer":"absent.safetensors"}}"#.utf8).write(to: index)
        #expect(throws: Error.self) { try VisualInput.validateWeights(in: directory) }
    }
}
