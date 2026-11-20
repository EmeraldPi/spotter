import SwiftUI

/// Equal cells: one fills the space, two stack (portrait) or sit side by side (landscape), three or four form 2×2.
/// Layout only: changing it never touches an engine.
struct MultiviewGridLayout: Layout {
    static let spacing: CGFloat = 4

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        proposal.replacingUnspecifiedDimensions(by: CGSize(width: 320, height: 480))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let frames = Self.frames(count: subviews.count, in: bounds.size)
        for (subview, frame) in zip(subviews, frames) {
            subview.place(
                at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY), anchor: .topLeading,
                proposal: ProposedViewSize(frame.size))
        }
    }

    /// Pure cell geometry, relative to the origin.
    static func frames(count: Int, in size: CGSize) -> [CGRect] {
        let gap = spacing
        switch count {
        case ..<1:
            return []
        case 1:
            return [CGRect(origin: .zero, size: size)]
        case 2:
            if size.height >= size.width {
                let h = (size.height - gap) / 2
                return [
                    CGRect(x: 0, y: 0, width: size.width, height: h),
                    CGRect(x: 0, y: h + gap, width: size.width, height: h),
                ]
            }
            let w = (size.width - gap) / 2
            return [
                CGRect(x: 0, y: 0, width: w, height: size.height),
                CGRect(x: w + gap, y: 0, width: w, height: size.height),
            ]
        default:
            let rows = (count + 1) / 2
            let w = (size.width - gap) / 2
            let h = (size.height - gap * CGFloat(rows - 1)) / CGFloat(rows)
            return (0..<count).map { index in
                let row = index / 2
                let y = CGFloat(row) * (h + gap)
                // An odd last tile spans the whole row.
                if index == count - 1, count.isMultiple(of: 2) == false {
                    return CGRect(x: 0, y: y, width: size.width, height: h)
                }
                return CGRect(x: CGFloat(index % 2) * (w + gap), y: y, width: w, height: h)
            }
        }
    }
}
