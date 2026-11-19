import SwiftUI
import SpotterModels

struct GameContextMenu: ViewModifier {
    let game: Game
    @Environment(PreferencesStore.self) private var preferencesStore

    func body(content: Content) -> some View {
        content.contextMenu {
            ForEach([game.away, game.home], id: \.key) { team in
                let isFavorite = preferencesStore.preferences.isFavorite(team.key)
                Button(isFavorite ? "Remove \(team.shortName) from Favorites" : "★ Favorite \(team.shortName)") {
                    preferencesStore.toggleFavorite(team.favoriteTeam)
                }
            }
        }
    }
}

extension View {
    func gameContextMenu(for game: Game) -> some View {
        modifier(GameContextMenu(game: game))
    }
}
