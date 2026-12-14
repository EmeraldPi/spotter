import Foundation

/// Whether a fetch was a full discovery refresh or a targeted live poll.
public enum ScheduleFetchKind: Sendable, Equatable {
    case full
    case poll
}

/// The outcome of one whole `fetch`: one row per query, in input (catalog) order.
public struct ScheduleFetchReport: Sendable, Equatable {
    public let queries: [ScheduleQueryDiagnostic]
    /// Completion time.
    public let timestamp: Date
    public let duration: Duration
    public let kind: ScheduleFetchKind
    /// When the fetch was triggered (wall clock); nil for reports built without a fetch.
    public let startedAt: Date?
    /// When the caller published this report's results; set by the publisher, nil for a raw client report.
    public let publishedAt: Date?

    public init(
        queries: [ScheduleQueryDiagnostic], timestamp: Date, duration: Duration,
        kind: ScheduleFetchKind = .full, startedAt: Date? = nil, publishedAt: Date? = nil
    ) {
        self.queries = queries
        self.timestamp = timestamp
        self.duration = duration
        self.kind = kind
        self.startedAt = startedAt
        self.publishedAt = publishedAt
    }

    /// A copy with publisher-side enrichment (publication time and per-query target counts) applied.
    public func enriched(publishedAt: Date, diagnostics: [ScheduleQueryDiagnostic]) -> ScheduleFetchReport {
        ScheduleFetchReport(
            queries: diagnostics, timestamp: timestamp, duration: duration, kind: kind,
            startedAt: startedAt, publishedAt: publishedAt)
    }
}
