import SwiftUI
import SpotterModels

struct TVGameHeaderTeam: View {
    let competitor: Competitor
    @Environment(PreferencesStore.self) private var preferencesStore

    var body: some View {
        let isFavorite = preferencesStore.preferences.isFavorite(competitor.key)
        VStack(spacing: 12) {
            TeamLogoView(competitor: competitor, size: 96)
            Text(competitor.displayName)
                .font(.headline)
                .multilineTextAlignment(.center)
            Button {
                preferencesStore.toggleFavorite(competitor.favoriteTeam)
            } label: {
                Label(isFavorite ? "Unfavorite \(competitor.shortName)" : "Favorite \(competitor.shortName)",
                    systemImage: isFavorite ? "star.fill" : "star")
                    .labelStyle(.iconOnly)
                    .foregroundStyle(isFavorite ? Color.yellow : Color.white)
            }
            .buttonStyle(.bordered)
        }
        .frame(maxWidth: .infinity)
    }
}
