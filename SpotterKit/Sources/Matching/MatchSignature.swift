import SpotterModels

public enum MatchSignature {
    /// Hash of what matching reads. Scores and clocks are excluded so live polling alone doesn't trigger a rematch.
    /// Independent of game order.
    public static func of(_ games: [Game]) -> Int {
        var total = 0
        for game in games {
            var hasher = Hasher()
            hasher.combine(game.id)
            hasher.combine(game.startDate)
            hasher.combine(game.status.state)
            hasher.combine(game.league.id)
            hasher.combine(game.league.sport)
            hasher.combine(game.league.abbreviation)
            // Tennis matches on the tournament, which ESPN reports as the event name.
            if game.league.sport == .tennis { hasher.combine(game.name) }
            for team in [game.away, game.home] {
                hasher.combine(team.key)
                hasher.combine(team.displayName)
                hasher.combine(team.shortName)
                hasher.combine(team.abbreviation)
                hasher.combine(team.location)
            }
            hasher.combine(game.broadcasts)
            total = total &+ hasher.finalize()
        }
        return total
    }
}
