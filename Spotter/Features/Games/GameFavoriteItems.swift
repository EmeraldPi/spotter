import SpotterModels

/// The favorite toggles a game offers (away then home, one per team key) and their titles.
enum GameFavoriteItems {
    static func items(for game: Game, preferences: Preferences) -> [(competitor: Competitor, isFavorite: Bool)] {
        var seen = Set<TeamKey>()
        return [game.away, game.home].compactMap { competitor in
            guard seen.insert(competitor.key).inserted else { return nil }
            return (competitor, preferences.isFavorite(competitor.key))
        }
    }

    static func menuTitle(shortName: String, isFavorite: Bool) -> String {
        isFavorite ? "Remove \(shortName) from Favorites" : "★ Favorite \(shortName)"
    }

    static func accessibilityTitle(shortName: String, isFavorite: Bool) -> String {
        isFavorite ? "Remove \(shortName) from Favorites" : "Favorite \(shortName)"
    }
}
