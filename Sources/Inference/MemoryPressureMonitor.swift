import Dispatch
import Foundation

enum MemoryPressureLevel: Sendable, Equatable {
    case warning
    case critical
}

protocol MemoryPressureMonitoring: Actor {
    func start(_ handler: @escaping @Sendable (MemoryPressureLevel) -> Void) async
    func stop() async
}

/// Watches OS memory-pressure events and forwards warning/critical to the provider.
actor SystemMemoryPressureMonitor: MemoryPressureMonitoring {
    private var source: DispatchSourceMemoryPressure?
    private var handler: (@Sendable (MemoryPressureLevel) -> Void)?

    func start(_ handler: @escaping @Sendable (MemoryPressureLevel) -> Void) async {
        guard source == nil else { return }
        self.handler = handler
        let source = DispatchSource.makeMemoryPressureSource(
            eventMask: [.warning, .critical],
            queue: DispatchQueue.global(qos: .utility)
        )
        source.setEventHandler { [weak self] in
            let level = Self.level(for: source.data)
            Task { await self?.receive(level) }
        }
        self.source = source
        source.resume()
    }

    func stop() async {
        source?.cancel()
        source = nil
        handler = nil
    }

    func receive(_ level: MemoryPressureLevel) {
        handler?(level)
    }

    static func level(for event: DispatchSource.MemoryPressureEvent) -> MemoryPressureLevel {
        event.contains(.critical) ? .critical : .warning
    }
}
