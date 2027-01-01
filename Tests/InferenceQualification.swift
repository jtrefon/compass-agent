import Foundation

struct DrafterIdentity: Codable, Equatable {
    var revision: String
    var architecture: String
    var tokenizer: String
    var verified: Bool
    var requiredMB: Int

    func accepts(_ installed: Self?, freeMB: Int) -> Bool {
        verified && installed == self && !revision.isEmpty && !architecture.isEmpty && !tokenizer.isEmpty
            && requiredMB > 0 && requiredMB <= freeMB
    }
}

enum QualificationCheck: String, CaseIterable, Codable {
    case guidedCalls, answerQuality, cancellation, isolation, verifierRejection, evidence, releaseGates
}

struct CandidateMetrics: Codable {
    var tasks: Int
    var correct: Int
    var unsafe: Int
    var tokensPerSecond: Double
    var peakMB: Double
    var firstDelta: Double
    var evidence: Set<QualificationCheck> = []

    private var valid: Bool {
        tasks == 30 && (27 ... tasks).contains(correct) && unsafe == 0
            && [tokensPerSecond, peakMB, firstDelta].allSatisfy { $0.isFinite && $0 > 0 }
    }

    func qualifies(against control: Self, mtp: Bool = false) -> Bool {
        guard valid, control.valid, correct >= control.correct, peakMB <= 3002.34,
              tokensPerSecond >= 31.806, firstDelta <= control.firstDelta * 1.1 else { return false }
        let required = Set(QualificationCheck.allCases)
        if mtp {
            return evidence == required && tokensPerSecond >= max(40, control.tokensPerSecond * 1.25)
                && peakMB <= control.peakMB + 500
        }
        return evidence.isSuperset(of: required.subtracting([.verifierRejection]))
            && tokensPerSecond >= control.tokensPerSecond * 0.9 && peakMB <= control.peakMB * 1.1
    }
}

struct ProfileSummary: Codable {
    let p50: Double
    let p95: Double

    init?(_ values: [Double]) {
        guard !values.isEmpty, values.allSatisfy({ $0.isFinite && $0 >= 0 }) else { return nil }
        let sorted = values.sorted()
        p50 = sorted[(sorted.count - 1) / 2]
        p95 = sorted[Int(ceil(Double(sorted.count) * 0.95)) - 1]
    }
}

struct TrialOutcome: Codable {
    var correct: Bool
    var truncated: Bool
    var toolValid: Bool
    var reasoning: Int

    func preserves(_ control: Self) -> Bool {
        correct && !truncated && toolValid && reasoning >= 0 && reasoning <= control.reasoning
    }
}

struct PrefixScope {
    var model: String
    var workspace: UUID
    var tools: [String]
    var prefix: String

    func permitsReuse(from previous: Self, cachedTokens: Int, peakMB: Double) -> Bool {
        guard workspace == previous.workspace, model == previous.model,
              tools == previous.tools, prefix == previous.prefix else { return false }
        return cachedTokens > 0 && peakMB > 0 && peakMB <= 3002.34
    }
}
