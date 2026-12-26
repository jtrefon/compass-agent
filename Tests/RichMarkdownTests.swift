import AppKit
@testable import CompassAgent
import SwiftUI
import Testing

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

// SPEC-033-AC1: block structure must render as themed views, not glued runs;
// the heading color is an explicit palette constant so the render is
// deterministic in tests.
// spec: SPEC-033-AC1
@MainActor
@Test("headings render with the theme heading color")
func headingsRenderThemed() throws {
    let bitmap = try assistantBitmap("## Section\n\nBody text.")
    #expect(containsColor(bitmap, CompassMarkdownStyle.heading, tolerance: 0.06))
}

// SPEC-033-AC2: fenced code renders with highlighted tokens and a themed
// background over the transcript bubble.
// spec: SPEC-033-AC2
@MainActor
@Test("fenced code renders highlighted tokens on a themed background")
func codeRendersHighlighted() throws {
    let bitmap = try assistantBitmap("```swift\nlet answer = 42\n```")
    #expect(containsColor(bitmap, CompassMarkdownStyle.codeBackground, tolerance: 0.04))
    #expect(containsColor(bitmap, CompassMarkdownStyle.keyword, tolerance: 0.06))
}

@MainActor
private func assistantBitmap(_ content: String) throws -> NSBitmapImageRep {
    let row = MessageRow(message: ChatMessage(role: .assistant, content: content))
    let renderer = ImageRenderer(content: row.frame(width: 600, height: 400).background(Color.white))
    renderer.scale = 2
    let image = try #require(renderer.nsImage)
    let tiff = try #require(image.tiffRepresentation)
    return try #require(NSBitmapImageRep(data: tiff))
}

private func containsColor(_ bitmap: NSBitmapImageRep, _ color: NSColor, tolerance: Double) -> Bool {
    var row = 0
    while row < bitmap.pixelsHigh {
        var column = 0
        while column < bitmap.pixelsWide {
            if let pixel = bitmap.colorAt(x: column, y: row), matches(pixel, color, tolerance: tolerance) {
                return true
            }
            column += 3
        }
        row += 3
    }
    return false
}

private func matches(_ pixel: NSColor, _ target: NSColor, tolerance: Double) -> Bool {
    guard let source = pixel.usingColorSpace(.sRGB), let want = target.usingColorSpace(.sRGB) else { return false }
    return abs(source.redComponent - want.redComponent) <= tolerance
        && abs(source.greenComponent - want.greenComponent) <= tolerance
        && abs(source.blueComponent - want.blueComponent) <= tolerance
}
