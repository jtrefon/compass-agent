import Darwin
import Foundation

struct SearchFilesTool: Tool {
    static let name = "search"
    static let description = "Find text across the workspace. Returns up to 50 matching lines with relative paths and line numbers."
    static let tier: PermissionTier = .readOnly
    static let timeout: Duration = .seconds(10)
    static let schema = JSONSchema(properties: [
        "pattern": .init(type: "string", description: "Nonempty text to find"),
        "regex": .init(type: "boolean", description: "Use a regular expression, default false")
    ], required: ["pattern"])

    let workspaceRoot: URL
    var started: @Sendable (Int32) async -> Void = { _ in }

    func run(arguments: [String: JSONValue], signal: AgentSignal) async throws -> ToolResultPayload {
        guard await !signal.isCancelled, !Task.isCancelled else { throw ToolError.cancelled }
        guard let pattern = arguments["pattern"]?.stringValue, !pattern.isEmpty,
              pattern.utf8.count <= 4096, !pattern.utf8.contains(0) else { return .failure("Invalid search pattern.") }
        let regex = arguments["regex"] == .bool(true)
        if regex, (try? Regex<AnyRegexOutput>(pattern)) == nil { return .failure("Invalid regular expression.") }
        let path = "/opt/homebrew/bin/rg"
        guard let executable = Bundle.main.url(forAuxiliaryExecutable: "rg") ??
            (FileManager.default.isExecutableFile(atPath: path) ? URL(fileURLWithPath: path) : nil)
        else { return .failure("Install ripgrep with Homebrew to search.") }
        let helper = executable.resolvingSymlinksInPath()
        let root = workspaceRoot.standardizedFileURL.resolvingSymlinksInPath()
        guard !WorkspacePolicy.protected(root.path) else { return .failure("Search unavailable in a sensitive folder.") }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/sandbox-exec")
        process.currentDirectoryURL = root
        process.environment = ["LC_ALL": "C"]
        process.standardInput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        var flags = ["-p", ProcessSandbox.searchProfile(root: root, executable: helper), helper.path,
                     "--no-config", "--no-ignore", "--hidden", "--no-follow", "--no-mmap", "--color=never",
                     "--sort=path", "-nH", "--max-count=50", "--max-columns=320", "--max-columns-preview"]
        for item in WorkspacePolicy.ignored + WorkspacePolicy.sensitive { flags += ["--iglob", "!\(item)"] }
        if !regex { flags.append("-F") }
        process.arguments = flags + ["--", pattern, "."]
        let output = Pipe()
        process.standardOutput = output
        try process.run()
        await started(process.processIdentifier)
        return try await collect(process, output.fileHandleForReading, signal)
    }

    private func collect(_ process: Process, _ pipe: FileHandle, _ signal: AgentSignal) async throws -> ToolResultPayload {
        defer {
            if process.isRunning { process.terminate() }
            process.waitUntilExit()
            try? pipe.close()
        }
        var bytes = Data()
        var lines = 0
        var buffer = [UInt8](repeating: 0, count: 8192)
        let descriptor = pipe.fileDescriptor
        guard fcntl(descriptor, F_SETFL, O_NONBLOCK) == 0 else { return .failure("Cannot read search results.") }
        while lines < 50, bytes.count < 65536 {
            guard await !signal.isCancelled, !Task.isCancelled else { throw ToolError.cancelled }
            let count = read(descriptor, &buffer, buffer.count)
            if count == 0 { break }
            if count < 0 {
                guard errno == EAGAIN || errno == EINTR else { return .failure("Search output failed.") }
                try await Task.sleep(for: .milliseconds(5))
                continue
            }
            let chunk = buffer.prefix(count)
            lines += chunk.count { $0 == 10 }
            bytes.append(contentsOf: chunk)
        }
        if bytes.isEmpty {
            process.waitUntilExit()
            return process.terminationStatus == 1 ? .success("No matches.") : .failure("Search failed. Check the pattern and folder.")
        }
        let matches = (String(data: bytes, encoding: .utf8) ?? "").split(separator: "\n").prefix(50).map {
            String(($0.hasPrefix("./") ? $0.dropFirst(2) : $0).prefix(320))
        }
        return .success(matches.joined(separator: "\n"))
    }
}
