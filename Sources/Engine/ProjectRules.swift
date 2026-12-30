import CryptoKit
import Darwin
import Foundation

struct ProjectRules: Sendable {
    let root: URL
    let directory: URL
    init(root: URL, directory: URL = AppSupport.directory("rules")) {
        self.root = root
        self.directory = directory
    }

    private var file: URL {
        let key = SHA256.hash(data: Data(root.path.utf8)).map { String(format: "%02x", $0) }.joined()
        return directory.appendingPathComponent(key)
    }

    func pin(_ text: String) throws {
        guard text.utf8.count <= 8192 else { throw ToolError.invalidArguments("Pinned rules exceed 8 KiB.") }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try Data(text.utf8).write(to: file, options: .atomic)
    }

    func read() throws -> [String] {
        try [root.appendingPathComponent("AGENTS.md"), root.appendingPathComponent("COMPASS.md"), file].compactMap { url in
            guard let handle = PathContainment.regularFile(url) else { return nil }
            defer { try? handle.close() }
            guard let data = try handle.read(upToCount: 8193), data.count <= 8192,
                  let text = String(data: data, encoding: .utf8), !text.isEmpty else { return nil }
            return text
        }
    }

    func pinned() throws -> String {
        try FileManager.default.fileExists(atPath: file.path) ? String(contentsOf: file, encoding: .utf8) : ""
    }
}
