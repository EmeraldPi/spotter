import SpotterAbout
import SwiftUI

/// About on tvOS: one short column of Settings rows without section headers (they scrolled out of reach above the focused row).
/// The component and credit lists are their own screens, titled in the fixed left pane. Every row is a focus stop with a
/// visible highlight. External URLs are shown as text, never as links (tvOS has no browser).
struct TVAboutView: View {
    var tabBarFade: TVTabBarFadeController?

    var body: some View {
        TVSettingsColumn {
            TVSettingsInfoRow(title: "Spotter", value: AppBuildInfo.versionText(info: Bundle.main.infoDictionary ?? [:]))
                .modifier(TVSettingsTopRow(tabBarFade: tabBarFade))
            TVSettingsInfoRow(title: "AetherEngine", value: EngineInfo.aetherEngineVersion)
            TVSettingsLinkRow(title: "Full License", detail: .shared(.license(resource: .spotter)))
            TVSettingsLinkRow(title: "Open-Source Components", detail: .components)
            TVSettingsLinkRow(title: "Development Credits", detail: .credits)
            TVSettingsInfoRow(title: "Source Code", detail: sourceText)
            TVSettingsInfoRow(title: "Privacy Policy", detail: AboutCatalog.privacyPolicyURL.absoluteString)
            TVSettingsNote(text: AboutCatalog.spotterLicenseNotice)
            TVSettingsNote(text: AboutCatalog.espnNotice)
            TVSettingsNote(text: AboutCatalog.contentNotice)
        }
    }

    private var sourceText: String {
        let url = AboutCatalog.sourceURL.absoluteString
        return AboutLookup.sourceRepositoryIsPublished ? url : "To be published\n\(url)"
    }
}
