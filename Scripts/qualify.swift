import Foundation

/// Review paired, externally recorded SPEC-036 and benchmark evidence. Never enables a model.
@main
struct CandidateReview: Decodable {
    let control: CandidateMetrics
    let candidate: CandidateMetrics
    let mtp: Bool
    let expected: DrafterIdentity?
    let installed: DrafterIdentity?
    let freeMB: Int

    static func main() throws {
        let data = FileHandle.standardInput.readDataToEndOfFile()
        let run = try JSONDecoder().decode(Self.self, from: data)
        if run.mtp, run.expected?.accepts(run.installed, freeMB: run.freeMB) != true {
            print("No compatible, verified drafter. Keep standard decoding.")
            exit(1)
        }
        guard run.candidate.qualifies(against: run.control, mtp: run.mtp) else {
            print("Candidate rejected. Retain the pinned model.")
            exit(1)
        }
        print("Reported metrics meet the comparison thresholds. Verify the underlying run artifacts before promotion.")
    }
}
