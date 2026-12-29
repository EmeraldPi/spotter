import SpotterAbout
import SwiftUI

/// One open-source component: license, version, its license texts (internal navigation), source URLs as text (never links on
/// tvOS) and notices.
struct TVOpenSourceDisclosureView: View {
    let disclosure: OpenSourceDisclosure
    var tabBarFade: TVTabBarFadeController?

    var body: some View {
        TVSettingsColumn {
            TVSettingsInfoRow(title: "License", detail: disclosure.license)
                .modifier(TVSettingsTopRow(tabBarFade: tabBarFade))
            if let version = disclosure.version {
                TVSettingsInfoRow(title: "Version", value: version)
            }
            ForEach(disclosure.licenses) { resource in
                TVSettingsLinkRow(title: resource.title, detail: .shared(.license(resource: resource)))
            }
            TVSettingsInfoRow(title: "Source Code", detail: disclosure.sourceURL.absoluteString)
            ForEach(disclosure.additionalSourceURLs, id: \.self) { url in
                TVSettingsInfoRow(title: "Additional Source", detail: url.absoluteString)
            }
            ForEach(disclosure.notices, id: \.self) { TVSettingsNote(text: $0) }
        }
    }
}
