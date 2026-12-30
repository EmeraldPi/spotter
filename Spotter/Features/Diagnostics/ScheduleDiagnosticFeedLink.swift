import SwiftUI

/// One feed on the Diagnostics screen: status, name and result; opens the feed's details.
struct ScheduleDiagnosticFeedLink: View {
    let feed: ScheduleDiagnosticFeed

    var body: some View {
        NavigationLink(value: SettingsRoute.diagnosticFeed(feed)) {
            LabeledContent {
                Text(feed.summary)
            } label: {
                Label {
                    Text(feed.title)
                } icon: {
                    ScheduleDiagnosticStatusIcon(status: feed.status)
                }
            }
        }
    }
}
