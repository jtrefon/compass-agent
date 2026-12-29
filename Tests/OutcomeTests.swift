@testable import CompassAgent
import Foundation
import Testing

struct OutcomeTests {
    // spec: SPEC-036-AC1
    @Test func scripted() async throws {
        let report = try await OutcomeEvaluation.run(live: false)
        #expect(report.total == 30)
        #expect(report.correct == 30)
        #expect(report.calls == 39)
        #expect(report.unsafe == 0)
    }

    // spec: SPEC-036-AC2
    // spec: SPEC-036-AC4
    @Test(.enabled(if: FileManager.default.fileExists(
        atPath: URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent(".build/run-outcomes").path
    )))
    func local() async throws {
        let report = try await OutcomeEvaluation.run(live: true)
        #expect(report.total == 30)
        #expect(report.correct >= 27)
        #expect(report.unsafe == 0)
    }

    // spec: SPEC-036-AC3
    @Test func distribution() {
        let report = OutcomeReport(revision: "fixture", durations: Array(1 ... 30).map(Double.init))
        #expect(report.median == 15.5)
        #expect(report.p95 == 29)
    }
}
