import Foundation

/// Filters model-authored image links before rendering (SPEC-033-AC3).
/// Model output is untrusted, so remote attachments stay offline.
/// http, file, and relative URLs are rewritten to their alt text and link
/// reference definitions with insecure URLs are dropped entirely.
enum MarkdownImagePolicy {
    /// Only resolve bundled resources. User-provided URLs have no corresponding asset.
    static let offlineAsset: @Sendable (URL) -> String = { _ in "" }

    static func sanitized(_ markdown: String) -> String {
        removingInsecureDefinitions(from: replacingInsecureInlineImages(in: markdown))
    }

    private static func replacingInsecureInlineImages(in text: String) -> String {
        let characters = Array(text)
        var result = ""
        var index = 0
        while index < characters.count {
            guard characters[index] == "!", index + 1 < characters.count,
                  characters[index + 1] == "["
            else {
                result.append(characters[index])
                index += 1
                continue
            }
            let altStart = index + 2
            guard let closeBracket = nextOccurrence(of: "]", in: characters, from: altStart) else {
                result.append(contentsOf: characters[index...])
                break
            }
            let alt = String(characters[altStart ..< closeBracket])
            let paren = closeBracket + 1
            guard paren < characters.count, characters[paren] == "(" else {
                result.append("!")
                index += 1
                continue
            }
            var urlEnd = paren + 1
            while urlEnd < characters.count, characters[urlEnd] != ")", characters[urlEnd] != " " {
                urlEnd += 1
            }
            let url = String(characters[(paren + 1) ..< urlEnd])
            let matchEnd = urlEnd < characters.count ? urlEnd + 1 : urlEnd
            if isSecure(url) {
                result.append(contentsOf: characters[index ..< matchEnd])
            } else {
                result.append(alt)
            }
            index = matchEnd
        }
        return result
    }

    private static func removingInsecureDefinitions(from text: String) -> String {
        text
            .components(separatedBy: "\n")
            .filter { line in
                insecureDefinitionURL(in: line) == nil
            }
            .joined(separator: "\n")
    }

    private static func insecureDefinitionURL(in line: String) -> String? {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        guard trimmed.hasPrefix("["), let close = trimmed.firstIndex(of: "]") else { return nil }
        var rest = trimmed[trimmed.index(after: close)...]
        while rest.first == " " {
            rest = rest.dropFirst()
        }
        guard rest.first == ":" else { return nil }
        let url = rest.dropFirst().trimmingCharacters(in: .whitespaces)
        guard !url.isEmpty else { return nil }
        return isSecure(url) ? nil : url
    }

    private static func isSecure(_ url: String) -> Bool {
        url.lowercased().hasPrefix("https://")
    }

    private static func nextOccurrence(of character: Character, in characters: [Character], from start: Int) -> Int? {
        var index = start
        while index < characters.count {
            if characters[index] == character { return index }
            index += 1
        }
        return nil
    }
}
