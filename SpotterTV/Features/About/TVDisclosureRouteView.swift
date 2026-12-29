import SpotterAbout
import SwiftUI

/// Resolves a route's disclosure ID against the catalog.
struct TVDisclosureRouteView: View {
    let id: String
    var tabBarFade: TVTabBarFadeController?

    var body: some View {
        if let disclosure = AboutLookup.disclosure(id: id) {
            TVOpenSourceDisclosureView(disclosure: disclosure, tabBarFade: tabBarFade)
        } else {
            ContentUnavailableView(AboutLookup.missingDisclosureText, systemImage: "questionmark.folder")
                .focusable()
        }
    }
}
