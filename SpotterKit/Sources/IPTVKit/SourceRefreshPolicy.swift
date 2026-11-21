import Foundation
import SpotterModels

public enum SourceRefreshPolicy {
    /// The documented defaults (24 h / 4 h). Live decisions use the user's `SourceRefreshIntervals`.
    public static let channelsMaxAge: Duration = SourceRefreshIntervals().channelsMaxAge
    public static let guideMaxAge: Duration = SourceRefreshIntervals().guideMaxAge

    public static func needsChannels(
        _ status: SourceStatus, now: Date, intervals: SourceRefreshIntervals = .init()
    ) -> Bool {
        isStale(status.channelsRefreshedAt, maxAge: intervals.channelsMaxAge, now: now)
    }

    /// Also true when channels were refreshed after the last guide refresh.
    public static func needsGuide(
        _ status: SourceStatus, now: Date, intervals: SourceRefreshIntervals = .init()
    ) -> Bool {
        guard let guideDate = status.guideRefreshedAt else { return true }
        if let channelsDate = status.channelsRefreshedAt, channelsDate > guideDate { return true }
        return isStale(guideDate, maxAge: intervals.guideMaxAge, now: now)
    }

    private static func isStale(_ date: Date?, maxAge: Duration, now: Date) -> Bool {
        guard let date else { return true }
        let seconds = Double(maxAge.components.seconds)
        return now.timeIntervalSince(date) >= seconds
    }
}
