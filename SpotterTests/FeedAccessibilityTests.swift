import SpotterModels
import Testing
@testable import Spotter

struct FeedAccessibilityTests {
    @Test func favoriteItemsListAwayThenHomeWithState() {
        let game = PreviewData.liveGame
        var preferences = Preferences()
        preferences.toggleFavorite(game.home.favoriteTeam)
        let items = GameFavoriteItems.items(for: game, preferences: preferences)
        #expect(items.map(\.competitor.key) == [game.away.key, game.home.key])
        #expect(items.map(\.isFavorite) == [false, true])
    }

    @Test func favoriteTitles() {
        #expect(GameFavoriteItems.menuTitle(shortName: "Lakers", isFavorite: false) == "★ Favorite Lakers")
        #expect(GameFavoriteItems.menuTitle(shortName: "Lakers", isFavorite: true) == "Remove Lakers from Favorites")
        #expect(GameFavoriteItems.accessibilityTitle(shortName: "Lakers", isFavorite: false) == "Favorite Lakers")
        #expect(GameFavoriteItems.accessibilityTitle(shortName: "Lakers", isFavorite: true) == "Remove Lakers from Favorites")
    }

    @Test func leagueLabelIsPluralized() {
        #expect(LeagueRowView.accessibilityLabel(leagueName: "NBA", gameCount: 1) == "NBA, 1 game")
        #expect(LeagueRowView.accessibilityLabel(leagueName: "NBA", gameCount: 3) == "NBA, 3 games")
        #expect(LeagueRowView.accessibilityLabel(leagueName: "NBA", gameCount: 0) == "NBA, 0 games")
    }
}
