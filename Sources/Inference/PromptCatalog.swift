import Foundation

/// Single source of prompt keys. Two files total, no per-phase variants.
enum PromptCatalog {
    static let system = "system"
    static let toolGuidance = "tool-guidance"

    static func load() throws -> String {
        let bundle = Bundle.main
        guard let systemURL = bundle.url(forResource: system, withExtension: "md"),
              let guidanceURL = bundle.url(forResource: toolGuidance, withExtension: "md")
        else {
            return ""
        }
        return try String(contentsOf: systemURL, encoding: .utf8)
            + "\n\n" + String(contentsOf: guidanceURL, encoding: .utf8)
    }
}
