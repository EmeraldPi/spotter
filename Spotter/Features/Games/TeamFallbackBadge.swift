import SwiftUI

/// The abbreviation badge shown when a team has no logo. Adaptive: legible on list rows and inside scoped dark gradients.
struct TeamFallbackBadge: View {
    let abbreviation: String

    var body: some View {
        Text(abbreviation.prefix(3))
            .font(.caption2.weight(.bold))
            .minimumScaleFactor(0.5)
            .lineLimit(1)
            .foregroundStyle(.primary)
            .padding(2)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(.fill.tertiary, in: .circle)
    }
}
