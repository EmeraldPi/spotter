public enum QueryDates: Sendable, Hashable {
    /// One call covering local yesterday through the day after tomorrow.
    case range
    /// One call per local day: today and tomorrow.
    case perDay
}

/// Which calendar day an event belongs to for a single-day site scoreboard query.
///
/// ESPN files a game under its slate date, which is not universally the device-local or UTC date:
/// a 02:00Z US-league game is a 21:00 Eastern start on the preceding slate. The planner derives each
/// target's date in its league's policy timezone (see `LeagueCatalog.scoreboardDatePolicy`), never
/// from the device calendar unless the policy says so.
public enum ScoreboardDatePolicy: Sendable, Hashable {
    /// America/New_York slate date (US leagues; handles DST via the named timezone).
    case eastern
    /// UTC calendar date.
    case utc
    /// Date in the injected (device) calendar.
    case deviceLocal
}
