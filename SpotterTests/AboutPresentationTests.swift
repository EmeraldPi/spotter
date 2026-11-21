import Foundation
import SpotterAbout
import Testing
@testable import Spotter

@MainActor
@Suite struct AboutPresentationTests {
    @Test func versionTextCoversAllCases() {
        #expect(AppBuildInfo.versionText(info: [
            "CFBundleShortVersionString": "1.0", "CFBundleVersion": "1",
        ]) == "1.0 (1)")
        #expect(AppBuildInfo.versionText(info: ["CFBundleShortVersionString": "2.3"]) == "2.3")
        #expect(AppBuildInfo.versionText(info: [:]) == "Unknown")
    }

    @Test func versionTextIgnoresWrongTypeMetadata() {
        #expect(AppBuildInfo.versionText(info: [
            "CFBundleShortVersionString": 1, "CFBundleVersion": ["x"],
        ]) == "Unknown")
        #expect(AppBuildInfo.versionText(info: [
            "CFBundleShortVersionString": "1.0", "CFBundleVersion": 7,
        ]) == "1.0")
        #expect(AppBuildInfo.versionText(info: [
            "CFBundleShortVersionString": "", "CFBundleVersion": "4",
        ]) == "Unknown")
    }

    @Test func linkedEngineVersionMatchesDisclosure() throws {
        let engine = try #require(AboutCatalog.disclosures.first { $0.id == "aetherengine" })
        #expect(engine.version == "7.70.0")
        #expect(engine.version == EngineInfo.aetherEngineVersion)
        #expect(AboutCatalog.aetherEngineVersion == EngineInfo.aetherEngineVersion)
    }

    @Test func allAboutRoutesHaveBundledTexts() async throws {
        for resource in LicenseResource.allCases {
            let text = try await LicenseBundle.text(for: resource)
            #expect(!text.isEmpty, "\(resource.filename)")
        }
        let zvbi = try #require(AboutCatalog.disclosures.first { $0.id == "libzvbi" })
        #expect(zvbi.licenses == [.lgpl21, .libzvbiMIT])
        let engine = try #require(AboutCatalog.disclosures.first { $0.id == "aetherengine" })
        #expect(engine.licenses.contains(.gpl3))
        #expect(AboutCatalog.disclosures.count == 7)
        #expect(AboutCatalog.skills.count == 3)
    }

    @Test func allLinksAreStaticHTTPS() {
        var urls = [AboutCatalog.sourceURL]
        for disclosure in AboutCatalog.disclosures {
            urls.append(disclosure.sourceURL)
            urls += disclosure.additionalSourceURLs
        }
        urls += AboutCatalog.skills.map(\.url)
        for url in urls {
            #expect(url.scheme == "https", "\(url)")
            #expect(url.query == nil, "\(url)")
        }
    }

    @Test func settingsRoutesResolveDisclosures() throws {
        #expect(AboutLookup.disclosure(id: "libzvbi")?.title == "libzvbi")
        #expect(AboutLookup.disclosure(id: "nope") == nil)
        #expect(AboutLookup.missingDisclosureText == "Disclosure not found")
        #expect(AboutLookup.licenseFailureText == "Couldn't load this bundled license.")
        let route = SettingsRoute.license(resource: .gpl3)
        #expect(route == .license(resource: .gpl3))
        #expect(SettingsRoute.disclosure(id: "a") != .disclosure(id: "b"))
    }

    @Test func unpublishedSourceRepositoryIsNotLinked() {
        #expect(AboutLookup.sourceRepositoryIsPublished == false)
        #expect(AboutCatalog.sourceURL.absoluteString == "https://github.com/EmeraldPi/spotter")
    }
}
