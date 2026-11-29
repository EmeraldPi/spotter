import SwiftUI

/// A centered row whose gap tightens (down to zero) so every control stays on screen at phone width; controls keep their
/// own size, so touch targets are never shrunk. When even zero spacing cannot fit (Display Zoom), the row wraps to two
/// lines split in the middle, which keeps the last controls (Fit/Fill and Rotate) together.
struct PlayerControlRowLayout: Layout {
    static let idealSpacing: CGFloat = 16
    static let lineSpacing: CGFloat = 8

    static func spacing(widths: [CGFloat], available: CGFloat) -> CGFloat {
        guard widths.count > 1 else { return 0 }
        let fit = (available - widths.reduce(0, +)) / CGFloat(widths.count - 1)
        return min(idealSpacing, max(0, fit))
    }

    /// One line when the controls fit at zero spacing, otherwise two lines split at the ceiling of half.
    static func rows(widths: [CGFloat], available: CGFloat) -> [Range<Int>] {
        guard widths.count > 1, widths.reduce(0, +) > available else { return [0..<widths.count] }
        let split = (widths.count + 1) / 2
        return [0..<split, split..<widths.count]
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let sizes = subviews.map { $0.sizeThatFits(.unspecified) }
        let widths = sizes.map(\.width)
        let available = proposal.width ?? .infinity
        let rows = Self.rows(widths: widths, available: available)
        var width: CGFloat = 0
        var height: CGFloat = 0
        for row in rows {
            let rowWidths = Array(widths[row])
            let spacing = Self.spacing(widths: rowWidths, available: available)
            width = max(width, rowWidths.reduce(0, +) + spacing * CGFloat(max(0, rowWidths.count - 1)))
            height += sizes[row].map(\.height).max() ?? 0
        }
        height += Self.lineSpacing * CGFloat(max(0, rows.count - 1))
        return CGSize(width: width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let sizes = subviews.map { $0.sizeThatFits(.unspecified) }
        let widths = sizes.map(\.width)
        var y = bounds.minY
        for row in Self.rows(widths: widths, available: bounds.width) {
            let rowWidths = Array(widths[row])
            let spacing = Self.spacing(widths: rowWidths, available: bounds.width)
            let lineHeight = sizes[row].map(\.height).max() ?? 0
            var x = bounds.midX - (rowWidths.reduce(0, +) + spacing * CGFloat(max(0, rowWidths.count - 1))) / 2
            for index in row {
                subviews[index].place(
                    at: CGPoint(x: x, y: y + lineHeight / 2), anchor: .leading, proposal: ProposedViewSize(sizes[index]))
                x += sizes[index].width + spacing
            }
            y += lineHeight + Self.lineSpacing
        }
    }
}
