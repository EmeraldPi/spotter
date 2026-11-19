import Foundation
import SpotterModels

/// Pure decision for what a full schedule refresh does to the store's state.
public enum ScheduleRefreshOutcome {
    public static func apply(
        result: ScheduleFetchResult, cached: [Game], lastFullFetch: Date?, now: Date
    ) -> (games: [Game], lastFullFetch: Date?, problem: String?) {
        if result.isCompleteFailure {
            if let lastFullFetch {
                let relative = lastFullFetch.formatted(.relative(presentation: .named))
                return (cached, lastFullFetch, "Couldn't reach ESPN. Showing schedule from \(relative).")
            }
            return (cached, lastFullFetch, "Couldn't reach ESPN.")
        }
        let games = ScheduleMerge.mergingPartialResult(cached: cached, result: result)
        let problem = result.failedQueries.isEmpty ? nil : "Some leagues couldn't load."
        return (games, now, problem)
    }
}
