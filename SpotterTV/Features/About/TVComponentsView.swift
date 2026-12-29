import SpotterAbout
import SwiftUI

/// The open-source components; each row opens its license, version, notices and source.
struct TVComponentsView: View {
    var tabBarFade: TVTabBarFadeController?

    var body: some View {
        TVSettingsColumn {
            ForEach(AboutCatalog.disclosures) { disclosure in
                TVSettingsLinkRow(title: disclosure.title, detail: .shared(.disclosure(id: disclosure.id)))
                    .modifier(TVSettingsTopRow(
                        tabBarFade: disclosure.id == AboutCatalog.disclosures.first?.id ? tabBarFade : nil))
            }
        }
    }
}
