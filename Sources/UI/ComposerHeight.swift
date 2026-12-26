import CoreGraphics

/// Pure composer height policy (SPEC-007-AC5): the composer tracks the
/// measured content height, clamped between the single-line control height
/// and the composer maximum so single-line input stays compact.
enum ComposerHeight {
    static let chrome: CGFloat = 6

    static func clamp(measured: CGFloat) -> CGFloat {
        max(DesignTokens.Control.height, min(measured + chrome, DesignTokens.Control.composerMaxHeight))
    }
}
