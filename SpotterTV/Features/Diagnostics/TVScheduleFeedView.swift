import SwiftUI

/// Everything known about one feed's last check. The first row of each part names the endpoint, so no header can scroll away.
struct TVScheduleFeedView: View {
    let feed: ScheduleDiagnosticFeed
    var tabBarFade: TVTabBarFadeController?

    var body: some View {
        TVSettingsColumn {
            ForEach(feed.parts, id: \.self) { part in
                TVSettingsInfoRow(title: "Endpoint", value: part.title)
                    .modifier(TVSettingsTopRow(tabBarFade: part == feed.parts.first ? tabBarFade : nil))
                ForEach(part.facts, id: \.self) { fact in
                    TVSettingsInfoRow(title: fact.label, detail: fact.value)
                }
            }
        }
    }
}
