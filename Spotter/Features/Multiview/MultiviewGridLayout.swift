import SwiftUI

/// Equal 16:9 tiles, centred: one column in portrait, two columns in landscape. A last row with one tile centres it.
/// Layout only: changing it never touches an engine.
struct MultiviewGridLayout: Layout {
    static let spacing = MultiviewLayoutMetrics.spacing
    static let aspectRatio: CGFloat = 16 / 9

    /// Forces one column (or not). Nil decides from the available size.
    var stacks: Bool?

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        proposal.replacingUnspecifiedDimensions(by: CGSize(width: 320, height: 480))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let frames = Self.frames(count: subviews.count, in: bounds.size, stacks: stacks)
        for (subview, frame) in zip(subviews, frames) {
            subview.place(
                at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY), anchor: .topLeading,
                proposal: ProposedViewSize(frame.size))
        }
    }

    /// Pure cell geometry, relative to the origin.
    static func frames(count: Int, in size: CGSize, stacks: Bool? = nil) -> [CGRect] {
        guard count > 0 else { return [] }
        let columns = count == 1 || (stacks ?? (size.height >= size.width)) ? 1 : 2
        let rows = (count + columns - 1) / columns
        let cell = CGSize(
            width: (size.width - spacing * CGFloat(columns - 1)) / CGFloat(columns),
            height: (size.height - spacing * CGFloat(rows - 1)) / CGFloat(rows))
        let tile = fitted(in: cell)
        let top = (size.height - rowSpan(tile.height, rows)) / 2
        return (0..<count).map { index in
            let row = index / columns
            let inRow = min(columns, count - row * columns)
            let leading = (size.width - rowSpan(tile.width, inRow)) / 2
            return CGRect(
                x: leading + CGFloat(index % columns) * (tile.width + spacing),
                y: top + CGFloat(row) * (tile.height + spacing), width: tile.width, height: tile.height)
        }
    }

    /// The largest 16:9 size inside `size`.
    static func fitted(in size: CGSize) -> CGSize {
        let width = max(0, min(size.width, size.height * aspectRatio))
        return CGSize(width: width, height: width / aspectRatio)
    }

    private static func rowSpan(_ length: CGFloat, _ count: Int) -> CGFloat {
        length * CGFloat(count) + spacing * CGFloat(count - 1)
    }
}
