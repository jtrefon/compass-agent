import Foundation
import Testing
@testable import CompassAgent

@Suite("PathContainment")
struct PathContainmentTests {
    private let root: URL = {
        let base = FileManager.default.temporaryDirectory
            .appendingPathComponent("compass-agent-path-tests-\(UUID().uuidString)", isDirectory: true)
        try! FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        return base
    }()

    @Test("accepts workspace-relative paths")
    func acceptsRelativePaths() throws {
        let containment = PathContainment(workspaceRoot: root)
        let resolved = try containment.resolve("Sources/App/AppContainer.swift")
        #expect(resolved.path == root.appendingPathComponent("Sources/App/AppContainer.swift").path)
        #expect(containment.relativePath(for: resolved) == "Sources/App/AppContainer.swift")
    }

    @Test("rejects absolute paths and parent traversal")
    func rejectsEscapes() {
        let containment = PathContainment(workspaceRoot: root)
        #expect(throws: ToolError.self) { try containment.resolve("/etc/passwd") }
        #expect(throws: ToolError.self) { try containment.resolve("../../etc/passwd") }
        #expect(throws: ToolError.self) { try containment.resolve("") }
    }

    @Test("rejects symlinks pointing outside the workspace")
    func rejectsSymlinkEscape() throws {
        let outside = root.deletingLastPathComponent()
            .appendingPathComponent("compass-agent-outside-\(UUID().uuidString)")
        try Data("secret".utf8).write(to: outside)
        defer { try? FileManager.default.removeItem(at: outside) }

        let link = root.appendingPathComponent("escape")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: outside)

        let containment = PathContainment(workspaceRoot: root)
        #expect(throws: ToolError.self) { try containment.resolve("escape") }
    }
}
