import SwiftUI

/// Single token namespace for spacing, radii, typography, and control heights.
enum DesignTokens {
    enum Spacing {
        static let xxs: CGFloat = 2
        static let xs: CGFloat = 4
        static let sm: CGFloat = 8
        static let md: CGFloat = 12
        static let lg: CGFloat = 16
        static let xl: CGFloat = 24
    }

    enum Radius {
        static let sm: CGFloat = 8
        static let md: CGFloat = 14
        static let lg: CGFloat = 20
    }

    enum Control {
        static let height: CGFloat = 34
        static let maxContentWidth: CGFloat = 760
        static let composerMaxHeight: CGFloat = 140
        static let windowMinWidth: CGFloat = 640
        static let windowMinHeight: CGFloat = 520
        static let approvalWidth: CGFloat = 480
    }

    enum Typography {
        static let body = Font.body
        static let caption = Font.caption
        static let mono = Font.system(.footnote, design: .monospaced)
    }
}
