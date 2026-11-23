import SwiftUI
import SpotterModels

struct GameContextMenu: ViewModifier {
    let game: Game

    func body(content: Content) -> some View {
        content
            .contextMenu { GameFavoriteButtons(game: game, forAccessibility: false) }
            .accessibilityActions { GameFavoriteButtons(game: game, forAccessibility: true) }
    }
}

extension View {
    func gameContextMenu(for game: Game) -> some View {
        modifier(GameContextMenu(game: game))
    }
}
