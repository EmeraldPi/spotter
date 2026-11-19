import Foundation
import SpotterModels

public enum SourceRefreshPolicy {
    public static let channelsMaxAge: Duration = .seconds(86_400)
    public static let guideMaxAge: Duration = .seconds(14_400)

    public static func needsChannels(_ status: SourceStatus, now: Date) -> Bool {
        isStale(status.channelsRefreshedAt, maxAge: channelsMaxAge, now: now)
    }

    /// Also true when channels were refreshed after the last guide refresh.
    public static func needsGuide(_ status: SourceStatus, now: Date) -> Bool {
        guard let guideDate = status.guideRefreshedAt else { return true }
        if let channelsDate = status.channelsRefreshedAt, channelsDate > guideDate { return true }
        return isStale(guideDate, maxAge: guideMaxAge, now: now)
    }

    private static func isStale(_ date: Date?, maxAge: Duration, now: Date) -> Bool {
        guard let date else { return true }
        let seconds = Double(maxAge.components.seconds)
        return now.timeIntervalSince(date) >= seconds
    }
}
