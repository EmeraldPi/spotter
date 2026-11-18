import Foundation

public enum RefreshPolicy {
    public static let foregroundStaleAfter: Duration = .seconds(300)
    public static let livePollInterval: Duration = .seconds(30)

    public static func shouldRefreshOnForeground(lastFetch: Date?, now: Date) -> Bool {
        guard let lastFetch else { return true }
        return now.timeIntervalSince(lastFetch) >= 300
    }

    public static func pollInterval(liveContentVisible: Bool) -> Duration? {
        liveContentVisible ? livePollInterval : nil
    }
}
