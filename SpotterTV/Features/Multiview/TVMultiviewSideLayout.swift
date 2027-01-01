import SwiftUI

/// The pinned tile large on the left, the others stacked beside it. With only two tiles the big one grows and the small
/// one sits over its bottom-right corner. All tiles are 16:9. The caller draws the pinned tile below (`zIndex`).
struct TVMultiviewSideLayout: Layout {
    /// With two tiles: the small one's size as a share of the big one's, and how much of it covers the big one.
    private static let cornerScale: CGFloat = 0.4
    private static let cornerOverlap: CGFloat = 0.27

    static func overlapsCorner(count: Int) -> Bool { count == 2 }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        proposal.replacingUnspecifiedDimensions(by: CGSize(width: 1920, height: 1080))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let pinned = subviews.firstIndex { $0[MultiviewFocusKey.self] } ?? 0
        let frames = Self.frames(count: subviews.count, pinned: pinned, in: bounds.size)
        for (subview, frame) in zip(subviews, frames) {
            subview.place(
                at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY), anchor: .topLeading,
                proposal: ProposedViewSize(frame.size))
        }
    }

    /// Pure cell geometry, in subview order, relative to the origin.
    static func frames(count: Int, pinned: Int, in size: CGSize) -> [CGRect] {
        guard count > 1 else { return MultiviewGridLayout.frames(count: count, in: size) }
        if overlapsCorner(count: count) { return cornerFrames(pinned: pinned, in: size) }
        let gap = MultiviewGridLayout.spacing
        let ratio = MultiviewGridLayout.aspectRatio
        // Three small tiles and their gaps are exactly as tall as the big one; fewer keep that size.
        let height = max(0, min(size.height, ((size.width - gap) / ratio + 2 * gap / 3) * 3 / 4))
        let big = CGSize(width: height * ratio, height: height)
        let smallHeight = max(0, (height - 2 * gap) / 3)
        let small = CGSize(width: smallHeight * ratio, height: smallHeight)
        let left = (size.width - big.width - gap - small.width) / 2
        let others = CGFloat(count - 1)
        var y = (size.height - small.height * others - gap * (others - 1)) / 2
        let clamped = min(max(pinned, 0), count - 1)
        return (0..<count).map { index in
            guard index != clamped else {
                return CGRect(origin: CGPoint(x: left, y: (size.height - height) / 2), size: big)
            }
            defer { y += small.height + gap }
            return CGRect(origin: CGPoint(x: left + big.width + gap, y: y), size: small)
        }
    }

    private static func cornerFrames(pinned: Int, in size: CGSize) -> [CGRect] {
        // Both tiles are 16:9 and overlap by the same share each way, so the pair is 16:9 too.
        let pair = MultiviewGridLayout.fitted(in: size)
        let bigScale = 1 / (1 + cornerScale * (1 - cornerOverlap))
        let big = CGRect(
            x: (size.width - pair.width) / 2, y: (size.height - pair.height) / 2,
            width: pair.width * bigScale, height: pair.height * bigScale)
        let small = CGSize(width: big.width * cornerScale, height: big.height * cornerScale)
        let corner = CGRect(
            x: big.minX + pair.width - small.width, y: big.minY + pair.height - small.height,
            width: small.width, height: small.height)
        return pinned == 1 ? [corner, big] : [big, corner]
    }
}
