import SwiftUI

/// The feeds of the last full refresh, or of the last live poll; each opens its details.
struct TVScheduleFeedsView: View {
    let live: Bool
    var tabBarFade: TVTabBarFadeController?
    @Environment(ScheduleStore.self) private var scheduleStore

    var body: some View {
        let overview = ScheduleDiagnosticsPresentation.overview(
            full: scheduleStore.lastFullReport, poll: scheduleStore.lastPollReport, games: scheduleStore.games,
            locale: .current, timeZone: .current)
        let feeds = (live ? overview?.liveFeeds : overview?.scheduleFeeds) ?? []
        TVSettingsColumn {
            ForEach(feeds) { feed in
                TVSettingsLinkRow(title: feed.title, value: feed.summary, detail: .shared(.diagnosticFeed(feed)))
                    .modifier(TVSettingsTopRow(tabBarFade: feed.id == feeds.first?.id ? tabBarFade : nil))
            }
            if live, let detail = overview?.liveDetail { TVSettingsNote(text: detail) }
        }
    }
}
