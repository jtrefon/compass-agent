@testable import CompassAgent
import Foundation
import Testing

@Suite("PathContainment", .serialized)
struct PathContainmentTests {
    private func makeRoot() throws -> URL {
        let base = FileManager.default.temporaryDirectory
            .appendingPathComponent("compass-agent-path-tests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        return base
    }

    // spec: SPEC-001-AC1
    @Test("accepts workspace-relative paths")
    func acceptsRelativePaths() throws {
        let root = try makeRoot()
        let containment = PathContainment(workspaceRoot: root)
        let resolved = try containment.resolve("Sources/App/AppContainer.swift")
        #expect(resolved.path == root.appendingPathComponent("Sources/App/AppContainer.swift").path)
        #expect(containment.relativePath(for: resolved) == "Sources/App/AppContainer.swift")
        #expect(containment.relativePath(for: root) == ".")
        #expect(containment.relativePath(for: URL(fileURLWithPath: "/tmp/elsewhere")) == "/tmp/elsewhere")
    }

    // spec: SPEC-001-AC2
    @Test("rejects absolute paths and parent traversal")
    func rejectsEscapes() throws {
        let root = try makeRoot()
        let containment = PathContainment(workspaceRoot: root)
        do {
            _ = try containment.resolve("/etc/passwd")
            Issue.record("expected absolute path rejection")
        } catch let error as ToolError {
            #expect(error.errorDescription?.contains("escapes workspace") == true)
        } catch {
            Issue.record("unexpected error: \(error)")
        }
        #expect(throws: ToolError.self) { try containment.resolve("../../etc/passwd") }
        #expect(throws: ToolError.self) { try containment.resolve("") }
    }

    // spec: SPEC-001-AC3
    @Test("rejects symlinks pointing outside the workspace")
    func rejectsSymlinkEscape() throws {
        let root = try makeRoot()
        let outside = root.deletingLastPathComponent()
            .appendingPathComponent("compass-agent-outside-\(UUID().uuidString)")
        try Data("secret".utf8).write(to: outside)
        defer { try? FileManager.default.removeItem(at: outside) }

        let link = root.appendingPathComponent("escape")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: outside)

        let containment = PathContainment(workspaceRoot: root)
        #expect(throws: ToolError.self) { try containment.resolve("escape") }
    }

    @Test("returns paths outside the workspace unchanged")
    func relativePathOutsideWorkspace() throws {
        let root = try makeRoot()
        let containment = PathContainment(workspaceRoot: root)
        let outside = URL(fileURLWithPath: "/tmp/compass-agent-outside-check")
        for _ in 0 ..< 10 {
            #expect(containment.relativePath(for: outside) == "/tmp/compass-agent-outside-check")
        }
    }
}

extension PathContainmentTests {
    // spec: SPEC-028-AC1
    @Test func kernelPaths() {
        for path in ["/var/a", "/tmp/b", "/Users/test", "/private/tmp/b"] {
            let expected = path == "/var/a" || path == "/tmp/b" ? "/private" + path : path
            #expect(PathContainment.kernelPath(URL(fileURLWithPath: path)) == expected)
        }
    }
}
