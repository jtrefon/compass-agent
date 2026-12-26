@testable import CompassAgent
import Foundation
import Testing

// SPEC-007-AC6: `AttributedString(markdown:)` consumes block syntax into
// presentation-intent attributes that SwiftUI's `Text` does not lay out, which
// glued whole replies into one run of text. The rendering helper therefore
// joins logical lines with explicit newline runs; fenced code blocks must pass
// through byte-for-byte unchanged.
// spec: SPEC-007-AC6
@Test("single line breaks survive as newline characters")
func singleLineBreaksRenderAsBreaks() {
    let reply = "first\nsecond\nthird"
    let rendered = ChatMarkdown.attributed(reply)
    #expect(String(rendered.characters) == reply, "line breaks were lost: \(String(rendered.characters).debugDescription)")
}

// spec: SPEC-007-AC6
@Test("fenced code blocks pass through unchanged")
func fencedCodeUnchanged() {
    let reply = "intro\n```swift\nlet a = 1\nlet b = 2\n```\noutro"
    let rendered = ChatMarkdown.attributed(reply)
    #expect(String(rendered.characters) == reply, "code block was modified")
}

// spec: SPEC-007-AC6
@Test("paragraph breaks are preserved")
func paragraphBreaksIntact() {
    let reply = "one\n\ntwo"
    #expect(String(ChatMarkdown.attributed(reply).characters) == reply)
}

// SPEC-007-AC7: block markers must not vanish into presentation intents that
// `Text` ignores; headings lose their hashes and render emphasized, unordered
// markers become bullets, ordered markers and thematic breaks stay literal,
// and inline markdown still applies inside each line.
// spec: SPEC-007-AC7
@Test("heading markers are removed and the heading is emphasized")
func headingMarkersRenderExplicitly() {
    let rendered = ChatMarkdown.attributed("## Notes")
    #expect(String(rendered.characters) == "Notes")
    #expect(rendered.inlinePresentationIntent == .stronglyEmphasized)
}

// spec: SPEC-007-AC7
@Test("unordered list markers render as bullets")
func unorderedMarkersRenderAsBullets() {
    let rendered = ChatMarkdown.attributed("- one\n* two\n+  three")
    #expect(String(rendered.characters) == "• one\n• two\n• three")
}

// spec: SPEC-007-AC7
@Test("ordered markers and thematic breaks stay literal")
func orderedAndThematicStayLiteral() {
    let rendered = ChatMarkdown.attributed("1. one\n2. two\n---\nafter")
    #expect(String(rendered.characters) == "1. one\n2. two\n---\nafter")
}

// spec: SPEC-007-AC7
@Test("inline markdown still applies within a line")
func inlineMarkdownAppliesPerLine() throws {
    let rendered = ChatMarkdown.attributed("plain\n**bold** tail")
    #expect(String(rendered.characters) == "plain\nbold tail")
    let chars = rendered.characters
    let boldRange = chars.index(chars.startIndex, offsetBy: 6) ..< chars.index(chars.startIndex, offsetBy: 10)
    let boldRun = try #require(rendered.runs.first { $0.range == boldRange })
    #expect(boldRun.inlinePresentationIntent == .stronglyEmphasized)
}
