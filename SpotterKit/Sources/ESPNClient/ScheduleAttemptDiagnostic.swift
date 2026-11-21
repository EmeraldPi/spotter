import Foundation
import SpotterModels

/// One HTTP attempt for one URL of a query. No Error, body or response address.
public struct ScheduleAttemptDiagnostic: Sendable, Equatable {
    public let query: LeagueQuery
    /// Zero-based position of the URL within the query's fan-out.
    public let urlIndex: Int
    /// One-based attempt number for this URL (1 or 2).
    public let attempt: Int
    public let request: ScheduleRequestLabel?
    public let outcome: ScheduleDiagnosticOutcome
    public let duration: Duration
    public let gameCount: Int
    public let timestamp: Date

    public init(
        query: LeagueQuery, urlIndex: Int, attempt: Int, request: ScheduleRequestLabel?,
        outcome: ScheduleDiagnosticOutcome, duration: Duration, gameCount: Int, timestamp: Date
    ) {
        self.query = query
        self.urlIndex = urlIndex
        self.attempt = attempt
        self.request = request
        self.outcome = outcome
        self.duration = duration
        self.gameCount = gameCount
        self.timestamp = timestamp
    }
}
