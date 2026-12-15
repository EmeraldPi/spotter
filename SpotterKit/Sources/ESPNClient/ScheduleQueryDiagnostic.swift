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
    /// Caller-side targets (game IDs this query was expected to cover) found in the query's usable games.
    /// Zero for reports the caller did not enrich.
    public let matchedTargetCount: Int
    /// Caller-side targets absent although at least one URL leg succeeded.
    public let missingTargetCount: Int
    /// Caller-side targets absent because every URL leg failed.
    public let failedTargetCount: Int
    /// When this query's games were published by the caller; nil until enriched.
    public let publishedAt: Date?

    public init(
        query: LeagueQuery, outcome: ScheduleDiagnosticOutcome, attemptsUsed: Int, requestCount: Int,
        duration: Duration, gameCount: Int, timestamp: Date, attempts: [ScheduleAttemptDiagnostic],
        matchedTargetCount: Int = 0, missingTargetCount: Int = 0, failedTargetCount: Int = 0, publishedAt: Date? = nil
    ) {
        self.query = query
        self.outcome = outcome
        self.attemptsUsed = attemptsUsed
        self.requestCount = requestCount
        self.duration = duration
        self.gameCount = gameCount
        self.timestamp = timestamp
        self.attempts = attempts
        self.matchedTargetCount = matchedTargetCount
        self.missingTargetCount = missingTargetCount
        self.failedTargetCount = failedTargetCount
        self.publishedAt = publishedAt
    }

    /// A copy with caller-side target counts and publication time applied.
    public func enriched(matched: Int, missing: Int, failed: Int, publishedAt: Date?) -> ScheduleQueryDiagnostic {
        ScheduleQueryDiagnostic(
            query: query, outcome: outcome, attemptsUsed: attemptsUsed, requestCount: requestCount,
            duration: duration, gameCount: gameCount, timestamp: timestamp, attempts: attempts,
            matchedTargetCount: matched, missingTargetCount: missing, failedTargetCount: failed,
            publishedAt: publishedAt ?? self.publishedAt)
    }

    /// Whether at least one URL leg's final attempt succeeded.
    public var hasSuccessfulLeg: Bool {
        var lastByURL: [Int: ScheduleDiagnosticOutcome] = [:]
        for attempt in attempts { lastByURL[attempt.urlIndex] = attempt.outcome }
        return lastByURL.values.contains(.ok)
    }
}
