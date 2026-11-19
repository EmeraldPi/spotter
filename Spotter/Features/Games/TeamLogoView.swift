import SwiftUI
import SpotterModels

struct TeamLogoView: View {
    let competitor: Competitor
    var size: CGFloat = 24

    @ScaledMetric(relativeTo: .body) private var scale = 1

    var body: some View {
        let side = size * scale
        AsyncImage(url: competitor.logoDarkURL ?? competitor.logoURL) { phase in
            if let image = phase.image {
                image.resizable().scaledToFit()
            } else {
                Text(competitor.abbreviation.prefix(3))
                    .font(.caption2.weight(.bold))
                    .minimumScaleFactor(0.5)
                    .lineLimit(1)
                    .foregroundStyle(.white)
                    .padding(2)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(.white.opacity(0.18), in: .circle)
            }
        }
        .frame(width: side, height: side)
        .accessibilityHidden(true)
    }
}
