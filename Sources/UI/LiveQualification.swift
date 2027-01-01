import Foundation

struct LiveSample: Codable {
    var activation: Double
    var partial: Double
    var endpoint: Double
    var response: Double
    var interruption: Double
}

struct LiveQualification: Codable {
    var builtIn: [LiveSample]
    var headset: [LiveSample]
    var permission: Bool
    var echo: Bool
    var adversarial: Bool
    var textGates: Bool
    var unintendedApprovals: Int
    var egress: Int
    var persisted: Int

    static func approved(bundle: Bundle = .main) -> Bool {
        guard let url = bundle.url(forResource: "LiveQualification", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let report = try? JSONDecoder().decode(Self.self, from: data) else { return false }
        return report.passed
    }

    var passed: Bool {
        permission && echo && adversarial && textGates &&
            unintendedApprovals == 0 && egress == 0 && persisted == 0 &&
            accepts(builtIn) && accepts(headset)
    }

    private func accepts(_ samples: [LiveSample]) -> Bool {
        guard samples.count >= 20 else { return false }
        let index = Int(ceil(0.95 * Double(samples.count))) - 1
        func percentile(_ field: KeyPath<LiveSample, Double>) -> Double {
            let values = samples.map { $0[keyPath: field] }
            guard values.allSatisfy({ $0.isFinite && $0 > 0 }) else { return .infinity }
            return values.sorted()[index]
        }
        return percentile(\.activation) < 150 && percentile(\.partial) < 300 &&
            percentile(\.endpoint) < 500 && percentile(\.response) <= 1500 && percentile(\.interruption) < 150
    }
}
