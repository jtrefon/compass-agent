import AppKit
import SwiftUI
import Textual

/// App theme for assistant markdown (SPEC-033). Palette constants are
/// explicit rather than system accent so rendering is deterministic in
/// tests; type and spacing follow DesignTokens.
enum CompassMarkdownStyle {
    static let heading = NSColor(srgbRed: 0.36, green: 0.29, blue: 0.68, alpha: 1)
    static let keyword = NSColor(srgbRed: 0.61, green: 0.14, blue: 0.58, alpha: 1)
    static let codeBackground = NSColor(srgbRed: 0.93, green: 0.94, blue: 0.98, alpha: 1)

    static var highlighterTheme: StructuredText.HighlighterTheme {
        StructuredText.HighlighterTheme(
            foregroundColor: DynamicColor(light: .primary, dark: .primary),
            backgroundColor: DynamicColor(
                light: Color(nsColor: codeBackground),
                dark: Color(nsColor: codeBackground)
            ),
            tokenProperties: [
                .keyword: AnyTextProperty(
                    .foregroundColor(
                        DynamicColor(light: Color(nsColor: keyword), dark: Color(nsColor: keyword))
                    )
                )
            ]
        )
    }
}

/// Headings render in the app heading color at semibold weight.
struct CompassHeadingStyle: StructuredText.HeadingStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(Color(nsColor: CompassMarkdownStyle.heading))
            .fontWeight(.semibold)
    }
}
