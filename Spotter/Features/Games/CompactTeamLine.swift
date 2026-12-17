import SwiftUI
import SpotterModels

struct CompactTeamLine: View {
    let competitor: Competitor
    let showsScore: Bool
    var surface: CompactTeamName.Surface = .compact

    var body: some View {
        HStack(spacing: 8) {
            TeamLogoView(competitor: competitor, size: 22)
            Text(CompactTeamName.label(for: competitor, surface: surface))
                .font(.subheadline.weight(.semibold))
                .lineLimit(1)
                .truncationMode(.tail)
            Spacer(minLength: 4)
            if showsScore {
                Text(competitor.scoreText)
                    .font(.subheadline.weight(.semibold))
                    .monospacedDigit()
            }
        }
    }
}
