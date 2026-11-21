import SpotterAbout
import SwiftUI

/// Resolves a route's disclosure ID against the catalog.
struct DisclosureRouteView: View {
    let id: String

    var body: some View {
        if let disclosure = AboutLookup.disclosure(id: id) {
            OpenSourceDisclosureView(disclosure: disclosure)
        } else {
            ContentUnavailableView(AboutLookup.missingDisclosureText, systemImage: "questionmark.folder")
        }
    }
}
