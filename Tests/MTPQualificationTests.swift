import Foundation
import MLX
import MLXLMCommon
import Testing

@Suite(.serialized)
struct MTPQualificationTests {
    // spec: SPEC-040-AC7
    @Test
    func compactHistory() throws {
        try Device.withDefaultDevice(.cpu) {
            let cache = MambaCache()
            let full = MLXArray(0 ..< 1024).reshaped(1, 256, 4)
            let tail = full[0..., (-3)..., 0...]
            cache[0] = tail
            cache[1] = full
            let offset = cache.offset
            let output = full + 1
            ProfilePrefill.finish(output, history: cache)
            #expect(output.asArray(Int.self) == Array(1 ... 1024))
            let copy = try #require(cache[0])
            #expect(copy !== tail)
            #expect(copy.shape == tail.shape)
            #expect(copy.dtype == tail.dtype)
            #expect(copy.asArray(Int.self) == tail.asArray(Int.self))
            #expect(cache[1] === full)
            #expect(cache.offset == offset)
        }
    }

    // spec: SPEC-040-AC8
    @Test
    func promptChunks() throws {
        for size in [1, 512, 513, 878, 1024, 1025] {
            let tokens = Array(0 ..< size)
            let chunks = try ProfilePrefill.chunks(tokens)
            #expect(chunks.flatMap(Array.init) == tokens)
            let sizes = chunks.map(\.count)
            #expect((sizes.max() ?? 0) - (sizes.min() ?? 0) <= 1)
            #expect(chunks.allSatisfy { !$0.isEmpty && $0.count <= 512 })
        }
        #expect(throws: ProfilePrefill.self) { try ProfilePrefill.chunks([]) }
    }

    // spec: SPEC-040-AC8
    @Test
    func telemetry() {
        var evidence = MTPProof()
        #expect(!evidence.complete)
        evidence.record(proposals: 5, accepted: 5, fallback: false)
        #expect(!evidence.complete)
        evidence.record(proposals: 4, accepted: 3, fallback: false)
        #expect(evidence.complete)
        evidence.record(proposals: nil, accepted: nil, fallback: true)
        #expect(!evidence.complete)
    }

    // spec: SPEC-040-AC8
    @Test
    func liveTiming() throws {
        var timing = LiveTiming()
        #expect(!timing.complete)
        try timing.record("ttftMs=100 durationMs=1100 tokens=800/44")
        try timing.record("ttftMs=300 durationMs=2300 tokens=700/82")
        #expect(timing.complete)
        #expect(timing.rate == 42)
        #expect(timing.first == 200)
        #expect(throws: LiveTiming.Failure.self) { try timing.record("ttftMs=-1 durationMs=0 tokens=0/0") }
        #expect(throws: LiveTiming.Failure.self) { try timing.record("missing") }
    }
}
