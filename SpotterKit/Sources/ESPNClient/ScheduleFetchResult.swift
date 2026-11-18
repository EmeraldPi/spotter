import SpotterModels

public struct ScheduleFetchResult: Sendable {
    public let games: [Game]
    public let failedQueries: [LeagueQuery]
    /// Number of queries that were attempted.
    let attemptedQueryCount: Int

    public init(games: [Game], failedQueries: [LeagueQuery], attemptedQueryCount: Int) {
        self.games = games
        self.failedQueries = failedQueries
        self.attemptedQueryCount = attemptedQueryCount
    }

    public var isCompleteFailure: Bool {
        games.isEmpty && failedQueries.count == attemptedQueryCount
    }
}
