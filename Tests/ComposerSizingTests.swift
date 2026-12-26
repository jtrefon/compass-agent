@testable import CompassAgent
import CoreGraphics
import Testing

// SPEC-007-AC5: the composer tracks measured content height, clamped between
// the single-line control height and the composer maximum. The CoreGraphics
// import keeps the expected-height arithmetic below on CGFloat operators;
// without it the literal drifts to Double and mismatches clamp's CGFloat.
// spec: SPEC-007-AC5
@Test("composer height clamps between control height and maximum")
func composerHeightClamps() {
    #expect(ComposerHeight.clamp(measured: 0) == DesignTokens.Control.height)
    #expect(ComposerHeight.clamp(measured: 20) == DesignTokens.Control.height)
    #expect(ComposerHeight.clamp(measured: 60) == 60 + ComposerHeight.chrome)
    #expect(ComposerHeight.clamp(measured: 1000) == DesignTokens.Control.composerMaxHeight)
}
