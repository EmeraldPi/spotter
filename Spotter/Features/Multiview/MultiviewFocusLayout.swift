import SwiftUI

/// The audible tile large, the rest small. Narrow or portrait space stacks large above small; wide space puts the
/// large tile left and the small ones in a trailing column.
struct MultiviewFocusLayout: Layout {
    static let spacing: CGFloat = 4
    /// Below this width (a compact iPad window or phone) the small tiles go underneath.
    static let sideBySideMinimumWidth: CGFloat = 600

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        proposal.replacingUnspecifiedDimensions(by: CGSize(width: 320, height: 480))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let focus = subviews.firstIndex { $0[MultiviewFocusKey.self] } ?? 0
        let frames = Self.frames(count: subviews.count, focus: focus, in: bounds.size)
        for (subview, frame) in zip(subviews, frames) {
            subview.place(
                at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY), anchor: .topLeading,
                proposal: ProposedViewSize(frame.size))
        }
    }

    static func usesStackedArrangement(_ size: CGSize) -> Bool {
        size.height >= size.width || size.width < sideBySideMinimumWidth
    }

    /// Pure cell geometry, in subview order, relative to the origin.
    static func frames(count: Int, focus: Int, in size: CGSize) -> [CGRect] {
        guard count > 0 else { return [] }
        guard count > 1 else { return [CGRect(origin: .zero, size: size)] }
        let gap = spacing
        let others = count - 1
        var large = CGRect.zero
        var small: [CGRect] = []
        if usesStackedArrangement(size) {
            let largeHeight = (size.height - gap) * 0.62
            large = CGRect(x: 0, y: 0, width: size.width, height: largeHeight)
            let w = (size.width - gap * CGFloat(others - 1)) / CGFloat(others)
            let y = largeHeight + gap
            small = (0..<others).map {
                CGRect(x: CGFloat($0) * (w + gap), y: y, width: w, height: size.height - y)
            }
        } else {
            let largeWidth = (size.width - gap) * 0.72
            large = CGRect(x: 0, y: 0, width: largeWidth, height: size.height)
            let x = largeWidth + gap
            let h = (size.height - gap * CGFloat(others - 1)) / CGFloat(others)
            small = (0..<others).map {
                CGRect(x: x, y: CGFloat($0) * (h + gap), width: size.width - x, height: h)
            }
        }
        var rest = small.makeIterator()
        let clamped = min(max(focus, 0), count - 1)
        return (0..<count).map { $0 == clamped ? large : (rest.next() ?? .zero) }
    }
}
