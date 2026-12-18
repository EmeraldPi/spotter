import SwiftUI
import SpotterModels

struct CompactTeamLine: View {
    let competitor: Competitor
    let showsScore: Bool
    var isFavorite: Bool = false

    var body: some View {
        HStack(spacing: 8) {
            TeamLogoView(competitor: competitor, size: 22)
            ViewThatFits(in: .horizontal) {
                ForEach(Array(CompactTeamName.candidates(for: competitor).enumerated()), id: \.offset) { _, name in
                    Text(name)
                }
            }
            .font(.subheadline.weight(.semibold))
            .lineLimit(1)
            if isFavorite {
                Image(systemName: "star.fill")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.yellow)
                    .accessibilityHidden(true)
            }
            Spacer(minLength: 4)
            if showsScore {
                Text(competitor.scoreText)
                    .font(.subheadline.weight(.semibold))
                    .monospacedDigit()
            }
        }
    }
}
