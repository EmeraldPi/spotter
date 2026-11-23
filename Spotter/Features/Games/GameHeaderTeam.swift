import SwiftUI
import SpotterModels

struct GameHeaderTeam: View {
    let competitor: Competitor
    @Environment(PreferencesStore.self) private var preferencesStore

    var body: some View {
        let isFavorite = preferencesStore.preferences.isFavorite(competitor.key)
        VStack(spacing: 8) {
            TeamLogoView(competitor: competitor, size: 72)
            Text(competitor.displayName)
                .font(.headline)
                .multilineTextAlignment(.center)
            Button {
                preferencesStore.toggleFavorite(competitor.favoriteTeam)
            } label: {
                Label(isFavorite ? "Unfavorite \(competitor.shortName)" : "Favorite \(competitor.shortName)",
                    systemImage: isFavorite ? "star.fill" : "star")
                    .labelStyle(.iconOnly)
                    .font(.title3)
                    .foregroundStyle(isFavorite ? Color.yellow : Color.white)
                    .frame(minWidth: 44, minHeight: 44)
            }
            .buttonStyle(.plain)
        }
        .frame(maxWidth: .infinity)
    }
}
