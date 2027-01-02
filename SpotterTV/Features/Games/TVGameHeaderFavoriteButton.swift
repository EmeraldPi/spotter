import SwiftUI
import SpotterModels

struct TVGameHeaderFavoriteButton: View {
    let competitor: Competitor
    @Environment(PreferencesStore.self) private var preferencesStore

    var body: some View {
        let isFavorite = preferencesStore.preferences.isFavorite(competitor.key)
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
}
