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

    /// Whether a live poll may start at monotonic `now`, given the last covering attempt's monotonic start.
    /// Never started is always due; exactly one interval after the last start is due; overdue stays due
    /// (the caller starts at most one poll then, so missed ticks never burst).
    public static func isPollDue(lastStartedAt: Duration?, now: Duration) -> Bool {
        guard let lastStartedAt else { return true }
        return now - lastStartedAt >= livePollInterval
    }

    /// Monotonic time until the next poll deadline; `.zero` when a poll is due now (or never started).
    public static func pollSleepDuration(lastStartedAt: Duration?, now: Duration) -> Duration {
        guard let lastStartedAt else { return .zero }
        let remaining = livePollInterval - (now - lastStartedAt)
        return remaining > .zero ? remaining : .zero
    }
}
