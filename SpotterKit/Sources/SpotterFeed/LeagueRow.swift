import SpotterModels

public struct LeagueRow: Identifiable, Equatable, Sendable {
    public let league: League
    public let games: [Game]
    public var id: String { league.id }

    public init(league: League, games: [Game]) {
        self.league = league
        self.games = games
    }
}
