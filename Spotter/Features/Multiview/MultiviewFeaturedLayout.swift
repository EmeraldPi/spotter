import SwiftUI

/// The pinned tile as large as fits, the others in a row over its lower part. All tiles are 16:9.
/// The caller draws the pinned tile below the others (`zIndex`).
struct MultiviewFeaturedLayout: Layout {
    /// A small tile's height as a share of the big one's.
    static let smallScale = MultiviewLayoutMetrics.smallScale
    static let inset = MultiviewLayoutMetrics.inset

    /// Centred on iPhone and iPad; Apple TV lines the row up with the trailing edge.
    var alignsTrailing = false

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        proposal.replacingUnspecifiedDimensions(by: CGSize(width: 480, height: 320))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let pinned = subviews.firstIndex { $0[MultiviewFocusKey.self] } ?? 0
        let frames = Self.frames(count: subviews.count, pinned: pinned, in: bounds.size, alignsTrailing: alignsTrailing)
        for (subview, frame) in zip(subviews, frames) {
            subview.place(
                at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY), anchor: .topLeading,
                proposal: ProposedViewSize(frame.size))
        }
    }

    /// Pure cell geometry, in subview order, relative to the origin.
    static func frames(count: Int, pinned: Int, in size: CGSize, alignsTrailing: Bool = false) -> [CGRect] {
        guard count > 0 else { return [] }
        let gap = MultiviewGridLayout.spacing
        let bigSize = MultiviewGridLayout.fitted(in: size)
        let big = CGRect(
            x: (size.width - bigSize.width) / 2, y: (size.height - bigSize.height) / 2,
            width: bigSize.width, height: bigSize.height)
        // Sized for three across, so a small tile keeps its size as streams come and go.
        let small = MultiviewGridLayout.fitted(
            in: CGSize(width: (size.width - 2 * inset - 2 * gap) / 3, height: big.height * smallScale))
        let others = CGFloat(count - 1)
        let row = small.width * others + gap * (others - 1)
        var x = alignsTrailing ? big.maxX - inset - row : (size.width - row) / 2
        let y = big.maxY - inset - small.height
        let clamped = min(max(pinned, 0), count - 1)
        return (0..<count).map { index in
            guard index != clamped else { return big }
            defer { x += small.width + gap }
            return CGRect(x: x, y: y, width: small.width, height: small.height)
        }
    }
}
