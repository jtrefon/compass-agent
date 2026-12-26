@testable import CompassAgent
import Foundation
import Testing

@Suite("ResourceGovernor")
struct ResourceGovernorTests {
    private func makeGovernor(
        physicalBytes: Int64 = 16000,
        rssBytes: Int64 = 1000,
        budget: ResourceBudget = ResourceBudget(
            modelLoadFraction: 0.5,
            kvHeadroomBytes: 1000,
            rssCeilingFraction: 0.75
        )
    ) -> (ResourceGovernor, MutableProbe) {
        let probe = MutableProbe(physicalBytes: physicalBytes, rssBytes: rssBytes)
        return (ResourceGovernor(probe: probe, budget: budget), probe)
    }

    // spec: SPEC-030-AC1
    @Test("authorizes a load only when projected peak fits the budget")
    func authorizesLoadWithinBudget() async throws {
        let (governor, _) = makeGovernor()

        try await governor.authorizeLoad(weightsBytes: 7000)

        do {
            try await governor.authorizeLoad(weightsBytes: 7001)
            Issue.record("expected insufficientHeadroom")
        } catch let error as ResourceError {
            #expect(error == .insufficientHeadroom(requestedBytes: 8001, budgetBytes: 8000))
            #expect(error.errorDescription?.contains("headroom") == true)
        }
    }

    // spec: SPEC-030-AC2
    @Test("generation settings bound caches from the model spec")
    func settingsBoundCaches() {
        let spec = ModelCatalog.default
        let settings = InferenceSettings.default(for: spec)
        #expect(settings.maxKVSize == spec.contextLength)
        #expect(settings.prefillStepSize == 512)
        #expect(settings.maxTokens == 4096)
        #expect(settings.temperature == 0.3)
        #expect(settings.topP == 0.95)

        let parameters = settings.generateParameters()
        #expect(parameters.maxKVSize == spec.contextLength)
        #expect(parameters.prefill.stepSize == 512)
        #expect(parameters.maxTokens == 4096)
    }

    // spec: SPEC-030-AC3
    @Test("aborts when process RSS exceeds the ceiling")
    func rssCeilingEnforced() async throws {
        let (governor, probe) = makeGovernor()
        let ceiling = await governor.rssCeilingBytes()
        #expect(ceiling == 12000)

        probe.setRSS(11999)
        try await governor.checkRSS()
        probe.setRSS(12000)
        try await governor.checkRSS()

        probe.setRSS(12001)
        do {
            try await governor.checkRSS()
            Issue.record("expected rssCeilingExceeded")
        } catch let error as ResourceError {
            #expect(error == .rssCeilingExceeded(rssBytes: 12001, ceilingBytes: 12000))
        }
        let rss = await governor.currentRSSBytes()
        #expect(rss == 12001)
    }

    // spec: SPEC-030-AC4
    // spec: SPEC-034-AC4
    @Test("inference slots serialize callers in FIFO order")
    func inferenceSlotSerializes() async {
        let (governor, _) = makeGovernor()
        let events = EventRecorder()
        let gate = TestGate()

        let first = Task {
            await governor.acquireInferenceSlot()
            events.append("first-start")
            await gate.wait()
            events.append("first-end")
            await governor.releaseInferenceSlot()
        }
        #expect(await waitUntil { events.values == ["first-start"] })

        let second = Task {
            await governor.acquireInferenceSlot()
            events.append("second-start")
            events.append("second-end")
            await governor.releaseInferenceSlot()
        }
        #expect(await waitUntil { await governor.waitingCount == 1 })
        let third = Task {
            await governor.acquireInferenceSlot()
            events.append("third-start")
            events.append("third-end")
            await governor.releaseInferenceSlot()
        }

        #expect(await waitUntil { await governor.waitingCount == 2 })
        #expect(events.values == ["first-start"])

        await gate.release()
        await first.value
        await second.value
        await third.value
        #expect(events.values == ["first-start", "first-end", "second-start", "second-end", "third-start", "third-end"])
    }

    // spec: SPEC-030-AC1
    @Test("system memory probe reports plausible values")
    func systemProbeReportsValues() {
        let probe = SystemMemoryProbe()
        let snapshot = probe.snapshot()
        #expect(snapshot.physicalBytes > 0)
        #expect(snapshot.currentRSSBytes > 0)
        #expect(snapshot.availableBytes >= 0)
        #expect(probe.currentRSSBytes() > 0)
    }
}
