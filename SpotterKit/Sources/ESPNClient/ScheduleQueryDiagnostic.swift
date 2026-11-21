import Foundation
import SpotterModels

/// The result of one catalog query (one or two URLs).
public struct ScheduleQueryDiagnostic: Sendable, Equatable {
    public let query: LeagueQuery
    /// `.ok`, or the outcome of the first finally-failed URL in URL-index order.
    public let outcome: ScheduleDiagnosticOutcome
    /// The most attempts any one URL used (1 or 2; 0 when cancelled before any request), not a sum across days.
    public let attemptsUsed: Int
    /// The query's URL fan-out size.
    public let requestCount: Int
    /// Earliest URL start to latest URL completion (includes retry backoff; not a sum of concurrent durations).
    public let duration: Duration
    /// Unique successful game IDs within this query, before cross-query deduplication.
    public let gameCount: Int
    public let timestamp: Date
    /// Sorted by `(urlIndex, attempt)`.
    public let attempts: [ScheduleAttemptDiagnostic]

    public init(
        query: LeagueQuery, outcome: ScheduleDiagnosticOutcome, attemptsUsed: Int, requestCount: Int,
        duration: Duration, gameCount: Int, timestamp: Date, attempts: [ScheduleAttemptDiagnostic]
    ) {
        self.query = query
        self.outcome = outcome
        self.attemptsUsed = attemptsUsed
        self.requestCount = requestCount
        self.duration = duration
        self.gameCount = gameCount
        self.timestamp = timestamp
        self.attempts = attempts
    }
}
