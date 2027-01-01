import Foundation

@main
struct ReviewVoiceTrials {
    static func main() throws {
        let data = FileHandle.standardInput.readDataToEndOfFile()
        let report = try JSONDecoder().decode(LiveQualification.self, from: data)
        guard report.passed else {
            print("Live qualification failed. Retain manual review.")
            exit(1)
        }
        print("Reported metrics pass. Review the original trials and safety evidence before bundling.")
    }
}
