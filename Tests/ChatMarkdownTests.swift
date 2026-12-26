@testable import CompassAgent
import Foundation
import Testing

// SPEC-007-AC6: the model emits single newlines between logical lines, but
// markdown soft breaks collapse into spaces when rendered, gluing the reply
// together. The rendering helper turns those newlines into hard breaks; fenced
// code blocks must pass through byte-for-byte unchanged.
// spec: SPEC-007-AC6
@Test("single line breaks render as line breaks, not spaces")
func singleLineBreaksRenderAsBreaks() throws {
    let reply = "first\nsecond\nthird"
    let rendered = try AttributedString(markdown: ChatMarkdown.preservingLineBreaks(reply))
    let plain = String(rendered.characters)
    #expect(plain.contains("\n"), "line breaks were collapsed: \(plain.debugDescription)")
}

// spec: SPEC-007-AC6
@Test("fenced code blocks pass through unchanged")
func fencedCodeUnchanged() {
    let reply = "intro\n```swift\nlet a = 1\nlet b = 2\n```\noutro"
    let rendered = ChatMarkdown.preservingLineBreaks(reply)
    #expect(rendered.contains("let a = 1\nlet b = 2"), "code block was modified")
    #expect(!rendered.contains("let a = 1  "), "hard break injected into code")
}

// spec: SPEC-007-AC6
@Test("existing paragraph breaks are left intact")
func paragraphBreaksIntact() {
    let reply = "one\n\ntwo"
    #expect(ChatMarkdown.preservingLineBreaks(reply) == "one\n\ntwo")
}
