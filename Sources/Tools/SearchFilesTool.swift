import CryptoKit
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
        guard let executable = Bundle.main.url(forAuxiliaryExecutable: "rg")
        else { return .failure("Bundled search is missing. Reinstall Compass Agent.") }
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
                     "--sort=path", "-nH", "--null", "--max-count=50", "--max-columns=320", "--max-columns-preview"]
        for item in WorkspacePolicy.ignored + WorkspacePolicy.sensitive { flags += ["--iglob", "!\(item)"] }
        if !regex { flags.append("-F") }
        process.arguments = flags + ["--", pattern, "."]
        let output = Pipe()
        process.standardOutput = output
        let (exits, completion) = AsyncStream<Int32>.makeStream()
        process.terminationHandler = { child in
            completion.yield(child.terminationStatus)
            completion.finish()
        }
        try process.run()
        // The waiter must survive cancellation of the calling search until the child exits.
        let status = Task { await exits.first { _ in true } }
        await started(process.processIdentifier)
        let pipe = output.fileHandleForReading
        defer { try? pipe.close() }
        do {
            let result = try await collect(pipe, signal, status)
            if process.isRunning { process.terminate() }
            _ = await status.value
            return result
        } catch {
            if process.isRunning { process.terminate() }
            _ = await status.value
            throw error
        }
    }

    private func collect(_ pipe: FileHandle, _ signal: AgentSignal, _ status: Task<Int32?, Never>) async throws -> ToolResultPayload {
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
            return await status.value == 1 ? .success("No matches.") : .failure("Search failed. Check the pattern and folder.")
        }
        return Self.matches(bytes)
    }

    static func matches(_ bytes: Data) -> ToolResultPayload {
        var facts: [ReadFact] = []
        let lines = (String(data: bytes, encoding: .utf8) ?? "").split(separator: "\n").prefix(50)
        let rendered = lines.compactMap { line -> String? in
            let parts = line.split(separator: "\0", maxSplits: 1)
            guard parts.count == 2 else { return nil }
            let match = parts[1].split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false)
            guard match.count == 2, let number = Int(match[0]) else { return nil }
            let path = String(parts[0].hasPrefix("./") ? parts[0].dropFirst(2) : parts[0])
            let hash = SHA256.hash(data: Data(match[1].utf8)).map { String(format: "%02x", $0) }.joined()
            facts.append(ReadFact(path: path, hash: hash, lines: number ... number))
            return String("\(path):\(parts[1])".prefix(320))
        }
        return ToolResultPayload(content: rendered.joined(separator: "\n"), isError: false, matches: facts)
    }
}
