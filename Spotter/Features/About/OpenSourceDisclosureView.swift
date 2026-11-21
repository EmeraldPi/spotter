import SpotterAbout
import SwiftUI

struct OpenSourceDisclosureView: View {
    let disclosure: OpenSourceDisclosure

    var body: some View {
        List {
            Section {
                LabeledContent("License", value: disclosure.license)
                if let version = disclosure.version {
                    LabeledContent("Version", value: version)
                }
            }
            if !disclosure.notices.isEmpty {
                Section("Notices") {
                    ForEach(disclosure.notices, id: \.self) { Text($0) }
                }
            }
            Section("License texts") {
                ForEach(disclosure.licenses) { resource in
                    NavigationLink(value: SettingsRoute.license(resource: resource)) {
                        Text(resource.title)
                    }
                }
            }
            Section("Source") {
                Link(destination: disclosure.sourceURL) {
                    Text(verbatim: disclosure.sourceURL.absoluteString)
                }
                ForEach(disclosure.additionalSourceURLs, id: \.self) { url in
                    Link(destination: url) { Text(verbatim: url.absoluteString) }
                }
            }
        }
        .navigationTitle(disclosure.title)
        .navigationBarTitleDisplayMode(.inline)
    }
}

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

#Preview("libzvbi") {
    NavigationStack {
        OpenSourceDisclosureView(disclosure: AboutCatalog.disclosures.first { $0.id == "libzvbi" }!)
    }
    .dynamicTypeSize(.accessibility3)
}

#Preview("AetherEngine, dark") {
    NavigationStack {
        OpenSourceDisclosureView(disclosure: AboutCatalog.disclosures[0])
    }
    .preferredColorScheme(.dark)
}
