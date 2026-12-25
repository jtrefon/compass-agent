import Foundation
import OSLog

/// Structured, local-only diagnostics. Single append-only NDJSON trace in Application Support.
actor Diagnostics {
    private let log = OSLog(subsystem: "tdc.compass-agent", category: "agent")
    private let traceURL: URL
    private var handle: FileHandle?

    init(directory: URL? = nil) {
        let base = directory ?? FileManager.default
            .urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Compass Agent", isDirectory: true)
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        self.traceURL = base.appendingPathComponent("trace.ndjson")
    }

    func record(_ event: TraceEvent) {
        os_log("%{public}@", log: log, type: .info, event.message)
        guard let data = try? JSONEncoder().encode(event) else { return }
        var line = data
        line.append(0x0A)
        if handle == nil {
            let fd = open(traceURL.path, O_WRONLY | O_APPEND | O_CREAT | O_DSYNC | O_CLOEXEC, 0o600)
            if fd >= 0 { handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true) }
        }
        try? handle?.write(contentsOf: line)
    }

    struct TraceEvent: Codable, Sendable {
        let timestamp: Date
        let kind: String
        let message: String
        let toolName: String?
        let approved: Bool?

        init(kind: String, message: String, toolName: String? = nil, approved: Bool? = nil) {
            self.timestamp = Date()
            self.kind = kind
            self.message = message
            self.toolName = toolName
            self.approved = approved
        }
    }
}
