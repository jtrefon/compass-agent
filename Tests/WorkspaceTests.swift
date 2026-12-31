@testable import CompassAgent
import Foundation
import Synchronization
import Testing

private actor Investigator: ModelProvider {
    func stream(messages: [ChatMessage], tools: [ToolDefinition], signal: AgentSignal) -> AsyncThrowingStream<ModelEvent, Error> {
        AsyncThrowingStream { stream in
            if let result = messages.last?.toolResult {
                stream.yield(.textDelta(result.content.contains("Guide.md") ? "See Guide.md" : "No evidence"))
            } else {
                stream.yield(.toolCalls([ToolCall(id: "discover", name: "list", arguments: .object([:]))]))
            }
            stream.finish()
        }
    }
}

@MainActor
@Suite("Workspace investigation")
final class WorkspaceTests {
    private let historyDirectory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    deinit {
        try? FileManager.default.removeItem(at: root)
        try? FileManager.default.removeItem(at: historyDirectory)
    }

    private let root: URL
    private let app: AppContainer

    init() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        app = AppContainer(
            workspaceRoot: root,
            provider: Investigator(),
            recentsFile: root.appendingPathComponent("recent.json"),
            historyDirectory: historyDirectory
        )
    }

    private func call(_ name: String, _ args: [String: JSONValue] = [:], signal: AgentSignal = AgentSignal()) async -> ToolResult {
        await app.executor.execute(ToolCall(id: "test", name: name, arguments: .object(args)), signal: signal)
    }

    private func put(_ path: String, _ text: String) throws {
        let url = root.appendingPathComponent(path)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: url)
    }

    // spec: SPEC-009-AC1
    @Test func literal() async throws {
        try put("src/a.txt", "aXb\na.b\n")
        let result = await call("search", ["pattern": .string("a.b")])
        #expect(!result.isError)
        #expect(result.content.contains("src/a.txt:2:a.b"))
        #expect(!result.content.contains("aXb"))
        try put("hits", String(repeating: "abc\n", count: 100))
        let limited = await call("search", ["pattern": .string("abc")])
        #expect(limited.content.split(separator: "\n").count == 50)
    }

    // spec: SPEC-009-AC2
    @Test func regex() async throws {
        try put("words", "word123")
        let result = await call("search", ["pattern": .string("word[0-9]+"), "regex": .bool(true)])
        #expect(result.content.contains("words:1:word123"))
        #expect(await call("search", ["pattern": .string("["), "regex": .bool(true)]).isError)
        #expect(await call("search", ["pattern": .string("")]).isError)
        #expect(await !call("search", ["pattern": .string("absent")]).isError)
    }

    // spec: SPEC-009-AC3
    @Test func exclusions() async throws {
        for dir in [".git", ".build", "node_modules"] { try put("\(dir)/file", "needle private") }
        try put("data", "\0needle private")
        try put("public", "needle " + String(repeating: "x", count: 1000))
        let result = await call("search", ["pattern": .string("needle")])
        #expect(!result.isError)
        #expect(result.content.contains("public:1:needle"))
        #expect(!result.content.contains("private"))
        #expect(result.content.count <= 321)
    }

    // spec: SPEC-035-AC1
    @Test func pages() async throws {
        for index in 0 ... 50 { try put("nested/f\(index)", "") }
        let first = await call("list", ["path": .string("nested")])
        #expect(first.content.hasPrefix("nested/f0\n"))
        #expect(first.content.contains("offset=50"))
        let last = await call("list", ["path": .string("nested"), "offset": .int(50)])
        #expect(last.content.contains("nested/f9"))
        #expect(await call("list", ["path": .string("../")]).isError)
        #expect(await call("list", ["offset": .int(-1)]).isError)
        #expect(await call("list", ["path": .string("missing")]).isError)
    }

    // spec: SPEC-035-AC3
    @Test func investigation() async throws {
        try put("Guide.md", "Example")
        let history = try await app.loop.run(messages: [.init(role: .user, content: "Explain")], signal: AgentSignal())
        #expect(history.last?.content == "See Guide.md")
        #expect(history.contains { $0.toolResult?.content.contains("Guide.md") == true })
    }

    // spec: SPEC-028-AC1
    @Test func secrets() async throws {
        try put(".env.local", "secret-marker")
        try FileManager.default.createSymbolicLink(
            at: root.appendingPathComponent("alias"),
            withDestinationURL: root.appendingPathComponent(".env.local")
        )
        await app.approval.setHandler { _ in false }
        #expect(await call("read", ["path": .string("alias")]).isError)
        await app.approval.setHandler { _ in true }
        #expect(await call("read", ["path": .string(".env.local")]).content.contains("secret-marker"))
        await app.approval.setHandler { _ in false }
        #expect(await call("read", ["path": .string(".env.local")]).isError)
    }

    // spec: SPEC-028-AC1
    @Test func redirectedApproval() async throws {
        try put(".env", "original")
        try put(".env.other", "different")
        let path = root.appendingPathComponent(".env")
        await app.approval.setHandler { _ in
            do {
                try FileManager.default.removeItem(at: path)
                try FileManager.default.createSymbolicLink(atPath: path.path, withDestinationPath: ".env.other")
                return true
            } catch { return false }
        }
        let result = await call("read", ["path": .string(".env")])
        #expect(result.isError)
    }

    // spec: SPEC-028-AC2
    @Test func hiddenMatches() async throws {
        for name in [".aws/credentials", ".ssh/id_rsa", "key.pem", "Login.keychain-db", ".env", "Firefox/Profiles/a"] {
            try put(name, "match hidden")
        }
        try put("visible", "match public")
        let result = await call("search", ["pattern": .string("match")])
        #expect(result.content.contains("visible"))
        #expect(!result.content.contains("hidden"))
        #expect(await !call("list").content.contains("key.pem"))
    }
}

extension WorkspaceTests {
    // spec: SPEC-014-AC1
    @Test func selection() async throws {
        let blank = AppContainer(provider: Investigator(), recentsFile: root.appendingPathComponent("recent.json"))
        #expect(await blank.registry.definitions.isEmpty)
        #expect(blank.workspaceRoot == nil)
        #expect(!blank.selectWorkspace(root.appendingPathComponent("gone")))
        #expect(blank.selectWorkspace(root))
        try put("Guide.md", "ok")
        let call = ToolCall(id: "a", name: "read", arguments: .object(["path": .string("Guide.md")]))
        #expect(await blank.executor.execute(call, signal: AgentSignal()).content.hasSuffix("ok"))
    }

    // spec: SPEC-014-AC2
    @Test func recents() throws {
        let url = root.appendingPathComponent("recents.json")
        let first = AppContainer(provider: Investigator(), recentsFile: url)
        for index in 0 ... 11 {
            let folder = root.appendingPathComponent("dir\(index)")
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            #expect(first.selectWorkspace(folder))
        }
        let missing = root.appendingPathComponent("dir5")
        #expect(first.selectWorkspace(missing))
        try FileManager.default.removeItem(at: missing)
        let second = AppContainer(provider: Investigator(), recentsFile: url)
        #expect(second.recentWorkspaces.count == 10)
        #expect(second.recentWorkspaces.first?.lastPathComponent == "dir5")
        #expect(!second.selectWorkspace(missing))
        #expect(second.workspaceRoot == nil)
    }

    // spec: SPEC-014-AC3
    // spec: SPEC-037-AC3
    @Test func isolatedSwitch() async throws {
        try put("Guide.md", "A")
        let first = app.chatViewModel
        first.send("Explain")
        #expect(!app.selectWorkspace(root))
        #expect(await waitFor { !first.isSending })
        #expect(try FileManager.default.contentsOfDirectory(atPath: historyDirectory.path).count == 1)
        #expect(first.messages.last?.content == "See Guide.md")
        let next = root.appendingPathComponent("B")
        try FileManager.default.createDirectory(at: next, withIntermediateDirectories: true)
        #expect(app.selectWorkspace(next))
        #expect(app.chatViewModel.messages.isEmpty)
        app.chatViewModel.send("Explain")
        #expect(await waitFor { !app.chatViewModel.isSending })
        #expect(app.chatViewModel.messages.last?.content == "No evidence")
        #expect(first.messages.last?.content == "See Guide.md")
    }

    // spec: SPEC-035-AC2
    @Test func guidance() throws {
        let text = try PromptCatalog.load()
        #expect(!text.contains("bash"))
        #expect(!text.contains("edit"))
        #expect(app.suggestions.contains { $0.contains("workspace") })
        #expect(AppContainer(provider: Investigator()).suggestions.isEmpty)
    }

    // spec: SPEC-009-AC4
    @Test func cancellation() async {
        let signal = AgentSignal()
        await signal.cancel()
        let search = SearchFilesTool(workspaceRoot: root)
        await #expect(throws: ToolError.self) {
            try await search.run(arguments: ["pattern": .string("match")], signal: signal)
        }
        #expect(await call("search", ["pattern": .string("x")], signal: signal).isError)
    }

    // spec: SPEC-028-AC5
    @Test func childExit() async throws {
        try put("one", "needle")
        let pid = Mutex<Int32>(0)
        let search = SearchFilesTool(workspaceRoot: root) { child in pid.withLock { $0 = child } }
        let result = try await search.run(arguments: ["pattern": .string("needle")], signal: AgentSignal())
        #expect(!result.isError)
        let child = pid.withLock { $0 }
        try #require(child > 0)
        #expect(kill(child, 0) == -1)
    }

    // spec: SPEC-028-AC5
    @Test func cancelStartedSearch() async throws {
        let signal = AgentSignal()
        let pid = Mutex<Int32>(0)
        let search = SearchFilesTool(workspaceRoot: root) { child in
            pid.withLock { $0 = child }
            await signal.cancel()
        }
        await #expect(throws: ToolError.self) {
            try await search.run(arguments: ["pattern": .string("needle")], signal: signal)
        }
        let child = pid.withLock { $0 }
        try #require(child > 0)
        #expect(kill(child, 0) == -1)
    }

    // spec: SPEC-028-AC3
    @Test func localSession() async throws {
        try put("Guide.md", "Example")
        app.chatViewModel.send("Inspect files")
        #expect(await waitFor { !app.chatViewModel.isSending })
        #expect(app.chatViewModel.messages.contains { $0.role == .tool })
        #expect(app.chatViewModel.messages.last?.content == "See Guide.md")
    }
}

extension WorkspaceTests {
    // spec: SPEC-028-AC1
    @Test func approvalSheet() async throws {
        try put(".env", "secret")
        let task = Task { await call("read", ["path": .string(".env")]) }
        #expect(await waitFor { app.chatViewModel.pendingApproval != nil })
        #expect(app.chatViewModel.pendingApproval?.sensitive == true)
        app.chatViewModel.resolveApproval(false)
        #expect(await task.value.isError)
        let request = ApprovalRequest(toolName: "read", tier: .readOnly, summary: "private", sensitive: true)
        #expect(await !ApprovalController().authorize(request))
    }
}

extension WorkspaceTests {
    // spec: SPEC-028-AC5
    @Test(.timeLimit(.minutes(1)))
    func concurrentHelperExits() async throws {
        try put("one", "needle")
        let children = Mutex<[Int32]>([])
        let search = SearchFilesTool(workspaceRoot: root) { pid in children.withLock { $0.append(pid) } }
        try await withThrowingTaskGroup(of: Void.self) { group in
            for index in 0 ..< 8 {
                group.addTask {
                    let matched = index.isMultiple(of: 2)
                    let arguments = ["pattern": JSONValue.string(matched ? "needle" : "missing")]
                    let result = try await search.run(arguments: arguments, signal: AgentSignal())
                    #expect(!result.isError)
                    #expect(result.content.contains("needle") == matched)
                }
            }
            try await group.waitForAll()
        }
        let pids = children.withLock { $0 }
        #expect(pids.count == 8)
        for pid in pids { #expect(pid > 0 && kill(pid, 0) == -1) }
    }
}
