import SpotterAbout
import SwiftUI

/// The development credits, with their URLs as text.
struct TVCreditsView: View {
    var tabBarFade: TVTabBarFadeController?

    var body: some View {
        TVSettingsColumn {
            ForEach(AboutCatalog.skills) { skill in
                TVSettingsInfoRow(title: skill.title, detail: skill.url.absoluteString)
                    .modifier(TVSettingsTopRow(tabBarFade: skill.id == AboutCatalog.skills.first?.id ? tabBarFade : nil))
            }
        }
    }
}
