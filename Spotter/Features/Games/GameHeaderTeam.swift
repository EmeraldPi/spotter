import SwiftUI
import SpotterModels

struct GameHeaderTeam: View {
    let competitor: Competitor

    var body: some View {
        VStack(spacing: 8) {
            TeamLogoView(competitor: competitor, size: 72)
            Text(competitor.displayName)
                .font(.headline)
                .multilineTextAlignment(.center)
            GameHeaderFavoriteButton(competitor: competitor)
        }
        .frame(maxWidth: .infinity)
    }
}
