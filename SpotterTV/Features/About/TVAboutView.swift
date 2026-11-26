import SpotterAbout
import SwiftUI

/// About on tvOS: the phone's sections and copy. Every row is focusable (so the remote can scroll the page), and external URLs are
/// shown as text, never as links (tvOS has no browser). Internal disclosure and license rows still navigate.
struct TVAboutView: View {
    var body: some View {
        List {
            Section {
                LabeledContent("Spotter", value: AppBuildInfo.versionText(info: Bundle.main.infoDictionary ?? [:]))
                    .focusable()
                LabeledContent("AetherEngine", value: EngineInfo.aetherEngineVersion)
                    .focusable()
            }
            Section("Spotter") {
                Text(AboutCatalog.spotterLicenseNotice).focusable()
                NavigationLink(value: SettingsRoute.license(resource: .spotter)) {
                    Text("Full license")
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text("Source code")
                    if !AboutLookup.sourceRepositoryIsPublished {
                        Text("To be published")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    Text(verbatim: AboutCatalog.sourceURL.absoluteString)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                .accessibilityElement(children: .combine)
                .focusable()
                VStack(alignment: .leading, spacing: 2) {
                    Text("Privacy Policy")
                    Text(verbatim: AboutCatalog.privacyPolicyURL.absoluteString)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                .accessibilityElement(children: .combine)
                .focusable()
            }
            Section("Notices") {
                Text(AboutCatalog.espnNotice).focusable()
                Text(AboutCatalog.contentNotice).focusable()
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
                    VStack(alignment: .leading, spacing: 2) {
                        Text(skill.title)
                        Text(verbatim: skill.url.absoluteString)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    .accessibilityElement(children: .combine)
                    .focusable()
                }
            }
        }
        .navigationTitle("About")
    }
}
