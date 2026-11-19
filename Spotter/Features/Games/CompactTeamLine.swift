import SwiftUI
import SpotterModels

struct CompactTeamLine: View {
    let competitor: Competitor
    let showsScore: Bool

    var body: some View {
        HStack(spacing: 8) {
            TeamLogoView(competitor: competitor, size: 22)
            Text(competitor.abbreviation)
                .font(.subheadline.weight(.semibold))
            Spacer(minLength: 4)
            if showsScore {
                Text(competitor.scoreText)
                    .font(.subheadline.weight(.semibold))
                    .monospacedDigit()
            }
        }
    }
}
