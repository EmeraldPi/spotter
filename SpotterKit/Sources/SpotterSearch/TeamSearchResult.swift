import SpotterModels

public struct TeamSearchResult: Sendable, Hashable, Identifiable {
    public let team: FavoriteTeam
    public let league: League
    /// Live game first, otherwise the earliest scheduled game in the two-day window.
    public let nextGame: Game?

    public var id: TeamKey { team.key }

    public init(team: FavoriteTeam, league: League, nextGame: Game?) {
        self.team = team
        self.league = league
        self.nextGame = nextGame
    }
}
