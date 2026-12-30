/// The Diagnostics screen's content: one headline plus the feeds of the last full refresh and of the last live poll.
struct ScheduleDiagnosticsOverview: Equatable {
    let headline: String
    let detail: String
    let status: ScheduleDiagnosticFeed.Status
    let scheduleFeeds: [ScheduleDiagnosticFeed]
    let liveFeeds: [ScheduleDiagnosticFeed]
    let liveDetail: String?

    var problems: [ScheduleDiagnosticFeed] {
        (scheduleFeeds + liveFeeds).filter { $0.status != .ok }
    }
}
