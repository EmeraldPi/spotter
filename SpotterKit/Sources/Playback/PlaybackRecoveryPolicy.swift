/// The pinned numbers and fixed user-facing strings for bounded live recovery.
public enum PlaybackRecoveryPolicy {
    /// Delay before each of the four recovery attempts. An episode never spends more than these.
    public static let delays: [Duration] = [.seconds(1), .seconds(2), .seconds(4), .seconds(8)]
    /// How long an accepted retry or a fresh load may take to show a new nonmoving → playing edge.
    public static let observationBudget: Duration = .seconds(45)
    /// Uninterrupted healthy playback that re-arms the episode budget.
    public static let healthyRearm: Duration = .seconds(30)
    /// How long the live-resume notice stays visible.
    public static let noticeLifetime: Duration = .seconds(5)

    public static let reconnectingMessage = "Reconnecting…"
    public static let liveResumeNotice = "Playback resumed at the current live position."
}
