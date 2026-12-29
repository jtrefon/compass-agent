import Foundation
import OSLog

/// Structured, local-only diagnostics. Single append-only NDJSON trace in Application Support.
actor Diagnostics {
    private let log = OSLog(subsystem: "tdc.compass-agent", category: "agent")
    private let traceURL: URL
    private var handle: FileHandle?

    init(directory: URL? = nil) {
        let base = directory ?? AppSupport.directory()
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        self.traceURL = base.appendingPathComponent("trace.ndjson")
    }

    func record(_ event: TraceEvent) {
        os_log("%{public}@", log: log, type: .info, event.summary)
        guard let data = try? JSONEncoder().encode(event) else { return }
        var line = data
        line.append(0x0A)
        if handle == nil {
            let descriptor = open(traceURL.path, O_WRONLY | O_APPEND | O_CREAT | O_DSYNC | O_CLOEXEC, 0o600)
            if descriptor >= 0 { handle = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true) }
        }
        try? handle?.write(contentsOf: line)
    }

    struct TraceEvent: Codable, Sendable {
        let timestamp: Date
        let kind: String
        let message: String
        let toolName: String?
        let approved: Bool?
        var run: RunReport?

        init(kind: String, message: String, toolName: String? = nil, approved: Bool? = nil) {
            self.timestamp = Date()
            self.kind = kind
            self.message = message
            self.toolName = toolName
            self.approved = approved
        }

        /// Digest of the structured fields for logging and the diagnostics viewer.
        var summary: String {
            var text = timestamp.formatted(.iso8601)
            text += " \(kind)"
            if let toolName { text += " \(toolName)" }
            if let approved { text += " approved=\(approved)" }
            text += " \(message)"
            return text
        }
    }
}
