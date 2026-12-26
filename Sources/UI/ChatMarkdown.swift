import Foundation

/// Chat markdown rendering policy (SPEC-007-AC6): the model emits single
/// newlines between logical lines, but markdown soft breaks collapse into
/// spaces when rendered, gluing the reply into one paragraph. Outside fenced
/// code blocks, turn each content line's ending newline into a hard break (two
/// trailing spaces) so every logical line renders on its own. Fenced code
/// blocks pass through byte-for-byte so code is never corrupted.
enum ChatMarkdown {
    static func preservingLineBreaks(_ text: String) -> String {
        var inFence = false
        let lines = text.components(separatedBy: "\n")
        var out: [String] = []
        out.reserveCapacity(lines.count)
        for (index, line) in lines.enumerated() {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("```") {
                inFence.toggle()
                out.append(line)
                continue
            }
            if inFence {
                out.append(line)
                continue
            }
            let isLast = index == lines.count - 1
            let nextIsBlank = index + 1 < lines.count
                && lines[index + 1].trimmingCharacters(in: .whitespaces).isEmpty
            let alreadyHardBreak = line.hasSuffix("  ") || line.hasSuffix("\\")
            if isLast || nextIsBlank || trimmed.isEmpty || alreadyHardBreak {
                out.append(line)
            } else {
                out.append(line + "  ")
            }
        }
        return out.joined(separator: "\n")
    }
}
