import SpotterModels

public struct TeamSearchResult: Sendable, Hashable, Identifiable {
    public let team: FavoriteTeam
    public let league: League
    /// Live game first, otherwise the earliest scheduled game in the two-day window.
    public let nextGame: Game?
    /// Latest final game in the two-day window, surfaced only when there is no next game, so a team
    /// that already played today still shows its game instead of "no upcoming game".
    public let latestFinalGame: Game?

    public var id: TeamKey { team.key }

    public init(team: FavoriteTeam, league: League, nextGame: Game?, latestFinalGame: Game? = nil) {
        self.team = team
        self.league = league
        self.nextGame = nextGame
        self.latestFinalGame = latestFinalGame
    }
}
