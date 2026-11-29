import SwiftUI

/// A centered row whose gap tightens (down to zero) so every control stays on screen at phone width; controls keep their
/// own size, so touch targets are never shrunk.
struct PlayerControlRowLayout: Layout {
    static let idealSpacing: CGFloat = 16

    static func spacing(widths: [CGFloat], available: CGFloat) -> CGFloat {
        guard widths.count > 1 else { return 0 }
        let fit = (available - widths.reduce(0, +)) / CGFloat(widths.count - 1)
        return min(idealSpacing, max(0, fit))
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let sizes = subviews.map { $0.sizeThatFits(.unspecified) }
        let widths = sizes.map(\.width)
        let spacing = Self.spacing(widths: widths, available: proposal.width ?? .infinity)
        let width = widths.reduce(0, +) + spacing * CGFloat(max(0, widths.count - 1))
        return CGSize(width: width, height: sizes.map(\.height).max() ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let sizes = subviews.map { $0.sizeThatFits(.unspecified) }
        let spacing = Self.spacing(widths: sizes.map(\.width), available: bounds.width)
        var x = bounds.midX - (sizes.map(\.width).reduce(0, +) + spacing * CGFloat(max(0, sizes.count - 1))) / 2
        for (subview, size) in zip(subviews, sizes) {
            subview.place(at: CGPoint(x: x, y: bounds.midY), anchor: .leading, proposal: ProposedViewSize(size))
            x += size.width + spacing
        }
    }
}
