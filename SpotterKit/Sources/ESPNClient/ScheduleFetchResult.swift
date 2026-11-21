import SpotterModels

public struct ScheduleFetchResult: Sendable {
    public let games: [Game]
    public let failedQueries: [LeagueQuery]
    /// Number of queries that were attempted.
    let attemptedQueryCount: Int
    /// Per-query diagnostics; actual client fetches always supply one.
    public let report: ScheduleFetchReport?

    public init(
        games: [Game], failedQueries: [LeagueQuery], attemptedQueryCount: Int, report: ScheduleFetchReport? = nil
    ) {
        self.games = games
        self.failedQueries = failedQueries
        self.attemptedQueryCount = attemptedQueryCount
        self.report = report
    }

    public var isCompleteFailure: Bool {
        games.isEmpty && failedQueries.count == attemptedQueryCount
    }
}
