import AppKit
@testable import CompassAgent
import Foundation
import Testing

/// Gated real-weight smoke test. Run with:
///   COMPASS_RUN_MLX_SMOKE=1 xcodebuild test -only-testing:CompassAgentTests/MLXProviderIntegrationTests ...
/// Requires the pinned model in Application Support/Compass Agent/models (or ModelStore default dir).
@Suite("MLXProviderIntegration", .serialized)
struct MLXProviderIntegrationTests {
    private static let smokeEnabled: Bool = {
        if ProcessInfo.processInfo.environment["COMPASS_RUN_MLX_SMOKE"] == "1" { return true }
        let repositoryRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let marker = repositoryRoot.appendingPathComponent(".build/run-mlx-smoke")
        return FileManager.default.fileExists(atPath: marker.path)
    }()

    @MainActor private func fixture(_ text: String, chart: Bool) throws -> VisualInput {
        let bitmap = try #require(NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: 640,
            pixelsHigh: 320,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ))
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
        NSColor.white.setFill()
        NSRect(x: 0, y: 0, width: 640, height: 320).fill()
        if chart {
            NSColor.blue.setFill()
            NSRect(x: 100, y: 20, width: 120, height: 240).fill()
            NSColor.red.setFill()
            NSRect(x: 330, y: 20, width: 120, height: 80).fill()
        } else {
            if text == "Export" {
                NSColor.cyan.setFill()
                NSBezierPath(roundedRect: NSRect(x: 40, y: 90, width: 240, height: 100), xRadius: 16, yRadius: 16).fill()
            }
            text.draw(at: NSPoint(x: 65, y: 110), withAttributes: [.font: NSFont.systemFont(ofSize: 44), .foregroundColor: NSColor.black])
        }
        return try VisualInput(#require(bitmap.cgImage))
    }

    // spec: SPEC-039-AC4
    @Test(.enabled(if: smokeEnabled))
    func realVision() async throws {
        let store = ModelStore()
        let engine = MLXChatEngine(modelDirectory: store.directory, spec: store.spec)
        let probe = SystemMemoryProbe()
        let provider = MLXModelProvider(engine: engine, governor: ResourceGovernor(probe: probe), modelStore: store)
        let cases = [("Export", "What does this button say?", "export"),
                     ("Invoice 7359", "What is the invoice number?", "7359"),
                     ("", "What color is the tallest bar?", "blue")]
        for (text, question, expected) in cases {
            var message = ChatMessage(role: .user, content: question + " Answer in one word.")
            message.visual = try await fixture(text, chart: text.isEmpty)
            var answer = ""
            let started = Date()
            var peak = probe.currentRSSBytes()
            for try await event in await provider.stream(messages: [message], tools: [], signal: AgentSignal()) {
                peak = max(peak, probe.currentRSSBytes())
                if case let .textDelta(delta) = event {
                    if answer.isEmpty { print("Vision TTFT", Date().timeIntervalSince(started)) }
                    answer += delta
                }
            }
            print("Vision answer", answer, "sampled peak RSS", peak)
            #expect(answer.lowercased().contains(expected))
        }
    }

    // spec: SPEC-043-AC3
    @Test(.enabled(if: smokeEnabled))
    func screenshotObservation() async throws {
        let frame = try await fixture("Export", chart: false)
        let store = ModelStore()
        let provider = try MLXModelProvider(
            engine: MLXChatEngine(modelDirectory: store.directory, spec: store.spec),
            governor: ResourceGovernor(probe: SystemMemoryProbe()),
            modelStore: store,
            instructions: PromptCatalog.load()
        )
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: root) }
        let registry = ToolRegistry(tools: [ListFilesTool(workspaceRoot: root), ReadFileTool(workspaceRoot: root),
                                            SearchFilesTool(workspaceRoot: root), ScreenshotTool { frame }])
        let executor = ToolExecutor(
            registry: registry,
            approval: ApprovalController { $0.sensitive },
            containment: PathContainment(workspaceRoot: root)
        )
        let loop = AgentLoop(provider: provider, registry: registry, executor: executor)
        let request = ChatMessage(role: .user, content: "Use take_screenshot once. What is the button label? Reply with only the label.")
        let transcript = try await loop.run(messages: [request], signal: AgentSignal())
        #expect(transcript.compactMap(\.visual).count == 1)
        #expect(transcript.last?.content.lowercased().contains("export") == true)
    }

    @Test("streams a real response from the pinned local model", .enabled(if: smokeEnabled))
    func realModelStreamsText() async throws {
        let store = ModelStore()
        let state = store.state()
        #expect(state.isInstalled, "Pinned model is not installed at \(store.directory.path)")

        let probe = SystemMemoryProbe()
        let governor = ResourceGovernor(probe: probe)
        let engine = MLXChatEngine(modelDirectory: store.directory, spec: ModelCatalog.default)
        let provider = MLXModelProvider(
            engine: engine,
            governor: governor,
            modelStore: store,
            instructions: "You are a concise assistant. Answer in one short sentence."
        )

        let messages = [ChatMessage(role: .user, content: "Reply with exactly: pong")]
        var text = ""
        var completed = false
        let stream = await provider.stream(messages: messages, tools: [], signal: AgentSignal())
        for try await event in stream {
            switch event {
            case let .textDelta(delta):
                text += delta
            case .completed:
                completed = true
            default:
                break
            }
        }
        print("[MLX-SMOKE] text=\(text)")
        #expect(completed)
        #expect(!text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
    }

    @Test("emits a real structured tool call", .enabled(if: smokeEnabled))
    func realModelEmitsToolCall() async throws {
        let store = ModelStore()
        #expect(store.state().isInstalled, "Pinned model is not installed at \(store.directory.path)")

        let probe = SystemMemoryProbe()
        let governor = ResourceGovernor(probe: probe)
        let engine = MLXChatEngine(modelDirectory: store.directory, spec: ModelCatalog.default)
        let provider = MLXModelProvider(
            engine: engine,
            governor: governor,
            modelStore: store,
            instructions: "You are a coding agent. Use tools when asked to inspect files. Never invent file contents."
        )
        let tool = ToolDefinition(
            name: "read",
            description: "Read a text file inside the workspace.",
            schema: JSONSchema(
                properties: ["path": .init(type: "string", description: "Workspace-relative path")],
                required: ["path"]
            ),
            tier: .readOnly
        )
        let messages = [ChatMessage(
            role: .user,
            content: "Call the read tool with path 'sample.txt'. Do not answer in text until you have the tool result."
        )]

        var calls: [CompassAgent.ToolCall] = []
        var text = ""
        let stream = await provider.stream(messages: messages, tools: [tool], signal: AgentSignal())
        for try await event in stream {
            switch event {
            case let .textDelta(delta):
                text += delta
            case let .toolCalls(received):
                calls.append(contentsOf: received)
            default:
                break
            }
        }
        print("[MLX-SMOKE] toolCalls=\(calls) text=\(text)")
        #expect(!calls.isEmpty, "expected a structured tool call, got text: \(text)")
        #expect(calls.first?.name == "read")
        #expect(calls.first?.arguments == .object(["path": .string("sample.txt")]))
    }
}
