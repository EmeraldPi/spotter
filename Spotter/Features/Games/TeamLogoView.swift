import SwiftUI
import SpotterModels

struct TeamLogoView: View {
    let competitor: Competitor
    var size: CGFloat = 24

    @ScaledMetric(relativeTo: .body) private var scale = 1
    @Environment(\.colorScheme) private var colorScheme

    /// The logo variant that suits the local appearance: light prefers the standard logo, dark the dark variant,
    /// each falling back to the other. Pure so it can be tested without rendering or network.
    static func logoURL(for competitor: Competitor, colorScheme: ColorScheme) -> URL? {
        colorScheme == .dark
            ? competitor.logoDarkURL ?? competitor.logoURL
            : competitor.logoURL ?? competitor.logoDarkURL
    }

    /// Dynamic Type growth cap: at accessibility sizes uncapped logos would crush the score/time beside them.
    static let maximumScale: CGFloat = 1.35

    static func side(size: CGFloat, scale: CGFloat) -> CGFloat {
        size * min(max(scale, 0), maximumScale)
    }

    var body: some View {
        let side = Self.side(size: size, scale: scale)
        AsyncImage(url: Self.logoURL(for: competitor, colorScheme: colorScheme)) { phase in
            if let image = phase.image {
                image.resizable().scaledToFit()
            } else {
                // Adaptive: legible on light list rows and (inside a scoped dark environment) on gradient cards.
                Text(competitor.abbreviation.prefix(3))
                    .font(.caption2.weight(.bold))
                    .minimumScaleFactor(0.5)
                    .lineLimit(1)
                    .foregroundStyle(.primary)
                    .padding(2)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(.fill.tertiary, in: .circle)
            }
        }
        .frame(width: side, height: side)
        .accessibilityHidden(true)
    }
}
