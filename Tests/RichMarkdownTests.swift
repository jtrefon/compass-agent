@testable import CompassAgent
import SwiftUI
import Testing

// SPEC-007-AC6 regression guard: the model emits single newlines between
// logical lines, but markdown soft breaks collapse when rendered. Promotion
// turns them into hard breaks outside fences; fenced code passes through
// byte-for-byte and paragraph breaks survive.
// spec: SPEC-007-AC6
@Test("logical lines become hard breaks outside fences")
func logicalLinesBecomeHardBreaksOutsideFences() {
    #expect(MarkdownLineBreaks.promoted("first\nsecond\nthird") == "first  \nsecond  \nthird")
    #expect(MarkdownLineBreaks.promoted("one\n\ntwo") == "one\n\ntwo")
    let fenced = "intro\n```swift\nlet a = 1\nlet b = 2\n```\noutro"
    #expect(
        MarkdownLineBreaks.promoted(fenced) == "intro  \n```swift\nlet a = 1\nlet b = 2\n```\noutro",
        "fence handling changed semantics: \(MarkdownLineBreaks.promoted(fenced).debugDescription)"
    )
}

// SPEC-007-AC7: the preparation pipeline must not destroy block markers;
// Textual renders them (SPEC-033-AC1). Textual's layout cannot be flattened
// by ImageRenderer, so marker glyphs are verified in the app, not here.
// spec: SPEC-007-AC7
@Test("block markers survive preparation intact")
func blockMarkersSurvivePreparation() {
    let reply = "- one\n\n## Two\n\n1. x\n\n---\n"
    let prepared = MarkdownImagePolicy.sanitized(MarkdownLineBreaks.promoted(reply))
    #expect(prepared.contains("- one"))
    #expect(prepared.contains("## Two"))
    #expect(prepared.contains("1. x"))
    #expect(prepared.contains("---"))
}

// SPEC-033-AC1 + SPEC-033-AC2 smoke guard for the render wiring: the reply
// carries headings, lists, and a fenced code block so the block views and the
// highlighter theme both execute. Textual's text layout does not flatten
// offscreen (ImageRenderer yields a placeholder), so visual verification of
// structure and highlighting happens in the app; this guards against crashes.
// spec: SPEC-033-AC1
// spec: SPEC-033-AC2
@MainActor
@Test("structured reply renders without failing")
func structuredReplyRendersWithoutFailing() throws {
    let row = MessageRow(
        message: ChatMessage(role: .assistant, content: "## Section\n\n- one\n\n```swift\nlet x = 1\n```")
    )
    let renderer = ImageRenderer(content: row.frame(width: 600, height: 400))
    renderer.scale = 1
    let image = try #require(renderer.nsImage)
    #expect(image.size.width > 0)
}

// SPEC-033-AC3: model output is untrusted, so markdown image URLs are filtered
// to https before rendering; anything else degrades to its alt text.
// spec: SPEC-033-AC3
@Test("image policy keeps https URLs and rewrites every other scheme to alt text")
func imagePolicyIsHttpsOnly() {
    let markdown = """
    ![ok](https://example.com/a.png) ![cleartext](http://example.com/b.png) \
    ![local](file:///etc/passwd) ![relative](./img.png)
    """
    let sanitized = MarkdownImagePolicy.sanitized(markdown)
    #expect(sanitized.contains("https://example.com/a.png"), "https image was rewritten: \(sanitized)")
    #expect(!sanitized.contains("http://example.com/b.png"))
    #expect(!sanitized.contains("file:///etc/passwd"))
    #expect(!sanitized.contains("./img.png"))
    #expect(sanitized.contains("ok"))
    #expect(sanitized.contains("cleartext"))
    #expect(sanitized.contains("local"))
    #expect(sanitized.contains("relative"))
}

// spec: SPEC-033-AC3
@Test("image reference definitions are filtered too")
func imagePolicyCoversReferenceDefinitions() {
    let markdown = """
    ![pic][id]

    [id]: file:///etc/passwd
    """
    let sanitized = MarkdownImagePolicy.sanitized(markdown)
    #expect(!sanitized.contains("file:///etc/passwd"))
    #expect(!sanitized.contains("[id]:"), "orphan definition would leak the URL")
}

// SPEC-033-AC4: streaming delivers half-finished markdown; preparation must
// stay safe and leave fence interiors untouched.
// spec: SPEC-033-AC4
@Test("truncated markdown prepares safely")
func truncatedMarkdownPreparesSafely() {
    let prepared = MarkdownImagePolicy.sanitized(MarkdownLineBreaks.promoted("## Draft\n\n```swift\nlet x = "))
    #expect(prepared.hasSuffix("let x = "), "fence interior was modified: \(prepared.debugDescription)")
    #expect(prepared.contains("## Draft"))
}
