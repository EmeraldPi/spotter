import SwiftUI

/// Schedule diagnostics on tvOS: the health headline, any feed with a problem, then the feed lists and the log as their own
/// screens. Reads the injected store only; starts no fetch and offers no refresh.
struct TVScheduleDiagnosticsView: View {
    var tabBarFade: TVTabBarFadeController?
    @Environment(ScheduleStore.self) private var scheduleStore

    var body: some View {
        let overview = ScheduleDiagnosticsPresentation.overview(
            full: scheduleStore.lastFullReport, poll: scheduleStore.lastPollReport, games: scheduleStore.games,
            locale: .current, timeZone: .current)
        TVSettingsColumn {
            TVSettingsInfoRow(
                title: overview?.headline ?? ScheduleDiagnosticsPresentation.noDiagnosticsText, detail: overview?.detail)
                .modifier(TVSettingsTopRow(tabBarFade: tabBarFade))
            if let overview {
                ForEach(overview.problems) { feed in
                    TVSettingsLinkRow(title: feed.title, value: feed.summary, detail: .shared(.diagnosticFeed(feed)))
                }
                if !overview.scheduleFeeds.isEmpty {
                    TVSettingsLinkRow(
                        title: ScheduleDiagnosticsPresentation.scheduleFeedsTitle,
                        value: ScheduleDiagnosticsPresentation.groupSummary(overview.scheduleFeeds), detail: .scheduleFeeds)
                }
                if !overview.liveFeeds.isEmpty {
                    TVSettingsLinkRow(
                        title: ScheduleDiagnosticsPresentation.liveScoresTitle,
                        value: ScheduleDiagnosticsPresentation.groupSummary(overview.liveFeeds), detail: .liveScores)
                }
            }
            TVSettingsLinkRow(
                title: ScheduleDiagnosticsPresentation.activityLogTitle,
                value: scheduleStore.diagnosticLogEntries.count.formatted(), detail: .shared(.diagnosticLog))
        }
    }
}
