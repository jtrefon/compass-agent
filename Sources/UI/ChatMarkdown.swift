import Foundation

/// Chat markdown rendering policy (SPEC-007-AC6, SPEC-007-AC7).
///
/// `AttributedString(markdown:)` consumes block syntax (headings, list
/// markers, paragraph breaks) into presentation-intent attributes that
/// SwiftUI's `Text` does not lay out, which glued whole replies into a
/// single run of text. Instead each logical line is parsed inline, block
/// markers are converted to literal glyphs, and lines are joined with
/// explicit newline runs so `Text` renders every logical line on its own.
enum ChatMarkdown {
    static func attributed(_ text: String) -> AttributedString {
        var result = AttributedString("")
        var inFence = false
        let lines = text.components(separatedBy: "\n")
        for (index, line) in lines.enumerated() {
            if index > 0 {
                result += AttributedString("\n")
            }
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("```") {
                inFence.toggle()
                result += AttributedString(line)
            } else if inFence {
                result += AttributedString(line)
            } else {
                result += lineAttribute(line)
            }
        }
        return result
    }

    private static func lineAttribute(_ line: String) -> AttributedString {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        if isThematicBreak(trimmed) {
            return AttributedString(line)
        }
        if let heading = headingBody(trimmed) {
            var attr = inline(heading)
            attr.inlinePresentationIntent = .stronglyEmphasized
            return attr
        }
        if let list = listLine(line) {
            return list
        }
        return inline(line)
    }

    private static func inline(_ line: String) -> AttributedString {
        (try? AttributedString(markdown: line)) ?? AttributedString(line)
    }

    private static func isThematicBreak(_ trimmed: String) -> Bool {
        guard trimmed.count >= 3 else { return false }
        return trimmed.allSatisfy { $0 == "-" || $0 == "*" || $0 == "_" }
    }

    private static func headingBody(_ trimmed: String) -> String? {
        var index = trimmed.startIndex
        var hashes = 0
        while index < trimmed.endIndex, hashes < 6, trimmed[index] == "#" {
            hashes += 1
            index = trimmed.index(after: index)
        }
        guard hashes > 0, index < trimmed.endIndex, trimmed[index] == " " else { return nil }
        return String(trimmed[trimmed.index(after: index)...])
    }

    /// Converts `- item`, `* item`, `+ item` and `1. item` into literal
    /// bullets / kept numbers so markers survive rendering (SPEC-007-AC7).
    private static func listLine(_ line: String) -> AttributedString? {
        let indent = line.prefix { $0 == " " || $0 == "\t" }
        let rest = line.dropFirst(indent.count)
        if let marker = rest.first, "-*+".contains(marker) {
            let after = rest.dropFirst()
            guard after.first == " " || after.first == "\t" else { return nil }
            let body = after.drop { $0 == " " || $0 == "\t" }
            guard !body.isEmpty else { return nil }
            return AttributedString("\(indent)• ") + inline(String(body))
        }
        let digits = rest.prefix { $0.isNumber }
        guard !digits.isEmpty else { return nil }
        let afterDigits = rest.dropFirst(digits.count)
        guard let marker = afterDigits.first, marker == "." || marker == ")",
              let separator = afterDigits.dropFirst().first,
              separator == " " || separator == "\t"
        else { return nil }
        let body = afterDigits.dropFirst().drop { $0 == " " || $0 == "\t" }
        guard !body.isEmpty else { return nil }
        return AttributedString("\(indent)\(digits)\(marker) ") + inline(String(body))
    }
}
