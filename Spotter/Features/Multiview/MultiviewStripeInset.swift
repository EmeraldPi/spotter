import CoreGraphics

/// How far each tile's bottom stripe must lift so it clears whatever floats over the canvas bottom (tab bar, other-streams
/// bar). The canvas itself never changes size; only stripe text moves, and only inside its own tile.
enum MultiviewStripeInset {
    /// The inset actually applied: never more than the room left above the stripe, so a short tile keeps its stripe
    /// inside its bounds (it then overlaps the bar instead of being pushed out and clipped).
    /// `edgeInset` is the readout's padding on each vertical edge (the stripe lives inside it), so the room is measured
    /// against the inner height `tileHeight - 2·edgeInset`.
    static func clamped(_ inset: CGFloat, tileHeight: CGFloat, stripeHeight: CGFloat, edgeInset: CGFloat = 0) -> CGFloat {
        max(0, min(inset, tileHeight - 2 * edgeInset - stripeHeight))
    }

    /// Per tile, in the same order as `frames`: the part of `overlay` (the bottom band of the canvas) that the tile covers.
    static func insets(frames: [CGRect], canvasHeight: CGFloat, overlay: CGFloat) -> [CGFloat] {
        guard overlay > 0 else { return frames.map { _ in 0 } }
        let bandTop = canvasHeight - overlay
        return frames.map { frame in
            let covered = frame.maxY - max(frame.minY, bandTop)
            return min(max(covered, 0), frame.height)
        }
    }
}
