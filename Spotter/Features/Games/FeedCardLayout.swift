import SwiftUI

/// Width and footer rules for the horizontally scrolling feed cards, so text-size changes grow the card
/// instead of crushing its content.
enum FeedCardLayout {
    static let heroBaseWidth: CGFloat = 320
    static let compactBaseWidth: CGFloat = 220

    /// The scaled base width, never wider than the container (`available` is the container length, which the
    /// scroll view's content margins have already reduced).
    static func width(scaled: CGFloat, available: CGFloat) -> CGFloat {
        max(0, min(scaled, available))
    }

    /// Footer lines: one at ordinary sizes, three at accessibility sizes.
    static func footerLineLimit(for size: DynamicTypeSize) -> Int {
        size.isAccessibilitySize ? 3 : 1
    }
}
