import Foundation

/// Single path validator for all tools. Rejects absolute paths, `..` traversal, and symlink escapes.
struct PathContainment: Sendable {
    let workspaceRoot: URL

    init(workspaceRoot: URL) {
        self.workspaceRoot = workspaceRoot.standardizedFileURL.resolvingSymlinksInPath()
    }

    /// Foundation shortens these kernel paths through system symlinks.
    static func kernelPath(_ url: URL) -> String {
        let path = url.path
        return path.hasPrefix("/var/") || path.hasPrefix("/tmp/") ? "/private" + path : path
    }

    static func regularFile(_ url: URL) -> FileHandle? {
        let descriptor = open(kernelPath(url), O_RDONLY | O_NONBLOCK | O_CLOEXEC | O_NOFOLLOW_ANY)
        guard descriptor >= 0 else { return nil }
        var info = stat()
        guard fstat(descriptor, &info) == 0, info.st_mode & S_IFMT == S_IFREG else {
            close(descriptor)
            return nil
        }
        return FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
    }

    func resolve(_ rawPath: String) throws -> URL {
        guard !rawPath.isEmpty, !rawPath.utf8.contains(0), !rawPath.hasPrefix("/") else {
            throw ToolError.pathEscapesWorkspace(rawPath)
        }

        let root = workspaceRoot.path
        let candidate = workspaceRoot
            .appendingPathComponent(rawPath)
            .standardizedFileURL
            .resolvingSymlinksInPath()
            .path

        guard candidate == root || candidate.hasPrefix(root + "/") else {
            throw ToolError.pathEscapesWorkspace(rawPath)
        }

        return URL(fileURLWithPath: candidate, isDirectory: false)
    }

    func relativePath(for url: URL) -> String {
        let resolved = url.standardizedFileURL.resolvingSymlinksInPath().path
        let root = workspaceRoot.path
        if resolved == root { return "." }
        if resolved.hasPrefix(root + "/") {
            return String(resolved.dropFirst(root.count + 1))
        }
        return resolved
    }
}
