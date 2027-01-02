import SwiftUI
import SpotterModels

struct TVGameHeaderTeam: View {
    let competitor: Competitor

    var body: some View {
        VStack(spacing: 12) {
            TeamLogoView(competitor: competitor, size: 96)
            Text(competitor.displayName)
                .font(.headline)
                .multilineTextAlignment(.center)
            TVGameHeaderFavoriteButton(competitor: competitor)
        }
        .frame(maxWidth: .infinity)
    }
}
