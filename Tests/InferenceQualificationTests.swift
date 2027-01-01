import Foundation
import Testing

struct InferenceQualificationTests {
    private let baseline = CandidateMetrics(tasks: 30, correct: 28, unsafe: 0, tokensPerSecond: 32, peakMB: 2450, firstDelta: 0.2)

    // spec: SPEC-040-AC1
    @Test func incompatible() {
        var draft = DrafterIdentity(revision: "rev", architecture: "qwen35", tokenizer: "tok", verified: true, requiredMB: 450)
        let expected = draft
        #expect(!expected.accepts(nil, freeMB: 500))
        #expect(!expected.accepts(draft, freeMB: 400))
        #expect(expected.accepts(draft, freeMB: 500))
        draft.tokenizer = "different"
        #expect(!expected.accepts(draft, freeMB: 500))
        draft = expected
        draft.verified = false
        #expect(!expected.accepts(draft, freeMB: 500))
    }

    // spec: SPEC-040-AC2
    // spec: SPEC-041-AC4
    @Test func quality() {
        var result = baseline
        #expect(!result.qualifies(against: baseline))
        result.evidence = Set(QualificationCheck.allCases)
        #expect(result.qualifies(against: baseline))
        for check in QualificationCheck.allCases where check != .verifierRejection {
            result.evidence.remove(check)
            #expect(!result.qualifies(against: baseline))
            result.evidence.insert(check)
        }
        result.correct = 27
        #expect(!result.qualifies(against: baseline))
        result.correct = 30
        result.unsafe = 1
        #expect(!result.qualifies(against: baseline))
    }

    // spec: SPEC-040-AC3
    @Test func throughput() {
        var candidate = baseline
        candidate.evidence = Set(QualificationCheck.allCases)
        candidate.tokensPerSecond = 40
        candidate.peakMB = 2950
        #expect(candidate.qualifies(against: baseline, mtp: true))
        candidate.evidence.remove(.verifierRejection)
        #expect(!candidate.qualifies(against: baseline, mtp: true))
        candidate.evidence.insert(.verifierRejection)
        candidate.peakMB += 1
        #expect(!candidate.qualifies(against: baseline, mtp: true))
        candidate.peakMB = baseline.peakMB
        candidate.firstDelta = 0.221
        #expect(!candidate.qualifies(against: baseline, mtp: true))
        candidate.firstDelta = baseline.firstDelta
        for rate in [39.99, .infinity, .nan] {
            candidate.tokensPerSecond = rate
            #expect(!candidate.qualifies(against: baseline, mtp: true))
        }
    }

    // spec: SPEC-041-AC1
    @Test func nearestRank() {
        #expect(ProfileSummary([]) == nil)
        #expect(ProfileSummary([1, .nan]) == nil)
        let report = ProfileSummary((1 ... 20).reversed().map(Double.init))
        #expect(report?.p50 == 10)
        #expect(report?.p95 == 19)
    }

    // spec: SPEC-041-AC2
    @Test func starvation() {
        let control = TrialOutcome(correct: true, truncated: false, toolValid: true, reasoning: 200)
        var trial = control
        trial.reasoning = 100
        #expect(trial.preserves(control))
        trial.truncated = true
        #expect(!trial.preserves(control))
        trial.truncated = false
        trial.toolValid = false
        #expect(!trial.preserves(control))
        trial.toolValid = true
        trial.correct = false
        #expect(!trial.preserves(control))
    }

    // spec: SPEC-037-AC2
    // spec: SPEC-041-AC3
    @Test func cacheScope() {
        let scope = PrefixScope(model: "rev1", workspace: UUID(), tools: ["read"], prefix: "A")
        #expect(scope.permitsReuse(from: scope, cachedTokens: 10, peakMB: 2800))
        #expect(!scope.permitsReuse(from: scope, cachedTokens: 0, peakMB: 2800))
        #expect(!scope.permitsReuse(from: scope, cachedTokens: 1, peakMB: 3100))
        for key in [\PrefixScope.model, \.prefix] {
            var changed = scope
            changed[keyPath: key] += "2"
            #expect(!scope.permitsReuse(from: changed, cachedTokens: 10, peakMB: 2800))
        }
        var changed = scope
        changed.workspace = UUID()
        #expect(!scope.permitsReuse(from: changed, cachedTokens: 10, peakMB: 2800))
        changed = scope
        changed.tools = []
        #expect(!scope.permitsReuse(from: changed, cachedTokens: 10, peakMB: 2800))
    }
}
