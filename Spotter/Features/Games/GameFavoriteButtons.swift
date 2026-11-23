import SpotterModels
import SwiftUI

/// One favorite toggle per team; shared by the context menu (star glyph title) and VoiceOver actions (plain title).
struct GameFavoriteButtons: View {
    let game: Game
    let forAccessibility: Bool
    @Environment(PreferencesStore.self) private var preferencesStore

    var body: some View {
        ForEach(GameFavoriteItems.items(for: game, preferences: preferencesStore.preferences), id: \.competitor.key) { item in
            let name = item.competitor.shortName
            Button(
                forAccessibility
                    ? GameFavoriteItems.accessibilityTitle(shortName: name, isFavorite: item.isFavorite)
                    : GameFavoriteItems.menuTitle(shortName: name, isFavorite: item.isFavorite)
            ) {
                preferencesStore.toggleFavorite(item.competitor.favoriteTeam)
            }
        }
    }
}
