import SwiftUI

/// The abbreviation badge shown when a team has no logo. Adaptive: legible on list rows and inside scoped dark gradients.
/// The monogram is sized from the circle it fills rather than Dynamic Type: it is decorative (callers hide it from
/// accessibility), and scaling with text size made it truncate to "U…" at accessibility sizes inside a capped logo frame.
struct TeamFallbackBadge: View {
    let abbreviation: String
    /// Diameter of the circle the badge fills; the monogram is sized from it.
    let side: CGFloat

    var body: some View {
        Text(abbreviation.prefix(3))
            .font(.system(size: side * 0.4, weight: .bold))
            .minimumScaleFactor(0.5)
            .lineLimit(1)
            .foregroundStyle(.primary)
            .padding(2)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(.fill.tertiary, in: .circle)
    }
}
