import Foundation

/// The outcome of one whole `fetch`: one row per query, in input (catalog) order.
public struct ScheduleFetchReport: Sendable, Equatable {
    public let queries: [ScheduleQueryDiagnostic]
    /// Completion time.
    public let timestamp: Date
    public let duration: Duration

    public init(queries: [ScheduleQueryDiagnostic], timestamp: Date, duration: Duration) {
        self.queries = queries
        self.timestamp = timestamp
        self.duration = duration
    }
}
