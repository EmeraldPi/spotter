import SpotterAbout
import SwiftUI

struct AboutView: View {
    var body: some View {
        List {
            Section {
                LabeledContent("Spotter", value: AppBuildInfo.versionText(info: Bundle.main.infoDictionary ?? [:]))
                LabeledContent("AetherEngine", value: EngineInfo.aetherEngineVersion)
            }
            Section("Spotter") {
                Text(AboutCatalog.spotterLicenseNotice)
                NavigationLink(value: SettingsRoute.license(resource: .spotter)) {
                    Text("Full license")
                }
                if AboutLookup.sourceRepositoryIsPublished {
                    Link(destination: AboutCatalog.sourceURL) {
                        Text("Source code")
                    }
                } else {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Source code")
                        Text("To be published")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                        Text(verbatim: AboutCatalog.sourceURL.absoluteString)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .textSelection(.enabled)
                    }
                    .accessibilityElement(children: .combine)
                }
                Link(destination: AboutCatalog.privacyPolicyURL) {
                    Text("Privacy Policy")
                }
            }
            Section("Notices") {
                Text(AboutCatalog.espnNotice)
                Text(AboutCatalog.contentNotice)
            }
            Section("Open-source components") {
                ForEach(AboutCatalog.disclosures) { disclosure in
                    NavigationLink(value: SettingsRoute.disclosure(id: disclosure.id)) {
                        VStack(alignment: .leading) {
                            Text(disclosure.title)
                            Text(disclosure.license)
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
            Section("Development credits") {
                ForEach(AboutCatalog.skills) { skill in
                    Link(destination: skill.url) {
                        Text(skill.title)
                    }
                }
            }
        }
        .navigationTitle("About")
        .navigationBarTitleDisplayMode(.inline)
    }
}

#Preview {
    NavigationStack { AboutView() }
}

#Preview("Dark, large text") {
    NavigationStack { AboutView() }
        .preferredColorScheme(.dark)
        .dynamicTypeSize(.accessibility3)
}
