import Foundation
import SpotterModels

/// A typed, sanitized live event emitted while a fetch runs.
public enum ScheduleFetchEvent: Sendable, Equatable {
    case attemptFinished(ScheduleAttemptDiagnostic)
    case retryScheduled(query: LeagueQuery, urlIndex: Int, timestamp: Date)
    case queryFinished(ScheduleQueryDiagnostic)
}
