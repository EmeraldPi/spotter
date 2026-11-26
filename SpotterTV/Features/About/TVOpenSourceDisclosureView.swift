import SpotterAbout
import SwiftUI

/// One open-source component: license, version, notices, its license texts (internal navigation) and its source URLs shown as
/// text (never links on tvOS).
struct TVOpenSourceDisclosureView: View {
    let disclosure: OpenSourceDisclosure

    var body: some View {
        List {
            Section {
                LabeledContent("License", value: disclosure.license).focusable()
                if let version = disclosure.version {
                    LabeledContent("Version", value: version).focusable()
                }
            }
            if !disclosure.notices.isEmpty {
                Section("Notices") {
                    ForEach(disclosure.notices, id: \.self) { Text($0).focusable() }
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
                Text(verbatim: disclosure.sourceURL.absoluteString).focusable()
                ForEach(disclosure.additionalSourceURLs, id: \.self) { url in
                    Text(verbatim: url.absoluteString).focusable()
                }
            }
        }
        .navigationTitle(disclosure.title)
    }
}
