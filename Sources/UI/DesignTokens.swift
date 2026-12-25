import SwiftUI

/// Single token namespace for spacing, radii, typography, and control heights.
enum DesignTokens {
    enum Spacing {
        static let xs: CGFloat = 4
        static let sm: CGFloat = 8
        static let md: CGFloat = 12
        static let lg: CGFloat = 16
        static let xl: CGFloat = 24
    }

    enum Radius {
        static let sm: CGFloat = 8
        static let md: CGFloat = 12
        static let lg: CGFloat = 16
    }

    enum Control {
        static let height: CGFloat = 34
        static let minWindowWidth: CGFloat = 720
        static let maxContentWidth: CGFloat = 760
    }

    enum Typography {
        static let body = Font.body
        static let caption = Font.caption
        static let mono = Font.system(.footnote, design: .monospaced)
    }
}
