@testable import CompassAgent
import Dispatch
import Foundation
import Testing

@Suite("SystemMemoryPressureMonitor")
struct MemoryPressureMonitorTests {
    @Test("maps dispatch pressure events to levels")
    func mapsEvents() {
        #expect(SystemMemoryPressureMonitor.level(for: .critical) == .critical)
        #expect(SystemMemoryPressureMonitor.level(for: .warning) == .warning)
    }

    @Test("delivers events to the registered handler until stopped")
    func deliversToHandler() async {
        let monitor = SystemMemoryPressureMonitor()
        let received = EventRecorder()

        await monitor.start { level in
            received.append(level == .critical ? "critical" : "warning")
        }
        await monitor.start { _ in
            received.append("replaced")
        }
        await monitor.receive(.warning)
        #expect(received.values == ["warning"])

        await monitor.receive(.critical)
        #expect(received.values == ["warning", "critical"])

        await monitor.stop()
        await monitor.receive(.warning)
        #expect(received.values == ["warning", "critical"])
    }
}
