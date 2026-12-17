import Foundation
import Testing
@testable import SpotterAbout

@Suite struct AboutCatalogTests {
    private func disclosure(_ id: String) throws -> OpenSourceDisclosure {
        try #require(AboutCatalog.disclosures.first { $0.id == id })
    }

    @Test func sevenDisclosuresWithStableIDsAndTitles() {
        #expect(AboutCatalog.disclosures.map(\.id) == ["aetherengine", "ffmpeg", "dav1d", "zimg", "libzvbi", "libdovi", "anime4k"])
        #expect(AboutCatalog.disclosures.map(\.title) == ["AetherEngine", "FFmpeg", "dav1d", "zimg", "libzvbi", "libdovi", "Anime4K"])
        #expect(Set(AboutCatalog.disclosures.map(\.id)).count == 7)
    }

    @Test func noUnlinkedComponentsDisclosed() {
        for d in AboutCatalog.disclosures {
            let text = ([d.title, d.license] + d.notices).joined(separator: " ").lowercased()
            #expect(!text.contains("smbclient"))
            #expect(!text.contains("libtruehd"))
            #expect(d.id != "smbclient" && d.id != "libtruehd")
        }
    }

    @Test func versionsAndURLs() throws {
        #expect(try disclosure("aetherengine").version == "7.83.1")
        #expect(AboutCatalog.aetherEngineVersion == "7.83.1")
        #expect(try disclosure("ffmpeg").version == "FFmpegBuild 4.1.4")
        #expect(try disclosure("libdovi").version == "LibDovi 2.2.0 (libdovi 3.4.0)")
        for id in ["dav1d", "zimg", "libzvbi", "anime4k"] { #expect(try disclosure(id).version == nil) }

        #expect(AboutCatalog.sourceURL.absoluteString == "https://github.com/EmeraldPi/spotter")
        #expect(try disclosure("aetherengine").sourceURL.absoluteString == "https://github.com/superuser404notfound/AetherEngine/tree/7.83.1")
        let ff = try disclosure("ffmpeg")
        #expect(ff.sourceURL.absoluteString == "https://github.com/superuser404notfound/FFmpegBuild/tree/4.1.4")
        for id in ["dav1d", "zimg", "libzvbi"] {
            #expect(try disclosure(id).sourceURL == ff.sourceURL)
        }
        #expect(ff.additionalSourceURLs.map(\.absoluteString) == ["https://github.com/superuser404notfound/FFmpegBuild/releases/tag/4.1.4"])
        let dovi = try disclosure("libdovi")
        #expect(dovi.sourceURL.absoluteString == "https://github.com/superuser404notfound/LibDovi/tree/2.2.0")
        #expect(dovi.additionalSourceURLs.map(\.absoluteString) == ["https://github.com/quietvoid/dovi_tool/tree/libdovi-3.4.0"])
        #expect(try disclosure("anime4k").sourceURL.absoluteString == "https://github.com/bloc97/Anime4K/tree/7684e9586f8dcc738af08a1cdceb024cc184f426")
    }

    @Test func noticesAndLicenseLinks() throws {
        #expect(try disclosure("aetherengine").licenses == [.aetherEngine, .gpl3])
        #expect(try disclosure("ffmpeg").licenses.first == .lgpl21)
        #expect(try disclosure("dav1d").licenses == [.dav1d])
        #expect(try disclosure("zimg").licenses == [.zimg])
        #expect(try disclosure("libzvbi").licenses == [.lgpl21, .libzvbiMIT])
        #expect(try disclosure("libdovi").licenses == [.libdovi])
        #expect(try disclosure("anime4k").licenses == [.anime4k])

        let dovi = try disclosure("libdovi")
        let doviText = (dovi.notices + [dovi.license]).joined(separator: "\n")
        #expect(doviText.contains("quietvoid"))
        #expect(doviText.contains("MIT"))
        let anime = try disclosure("anime4k")
        #expect((anime.notices + [anime.license]).joined(separator: "\n").contains("Copyright (c) 2019-2021 bloc97"))
    }

    @Test func exactCopy() {
        #expect(AboutCatalog.spotterLicenseNotice == "GPL-3.0 (version 3 only) with an App Store / DRM exception.")
        #expect(AboutCatalog.espnNotice == "Schedule data from ESPN. Spotter is not affiliated with ESPN.")
        #expect(AboutCatalog.contentNotice == "Spotter provides no content; users supply their own IPTV service.")
    }

    @Test func skillCredits() {
        #expect(AboutCatalog.skills.map(\.url.absoluteString) == [
            "https://github.com/dpearson2699/swift-ios-skills",
            "https://github.com/conorluddy/ios-simulator-skill",
            "https://github.com/obra/superpowers",
        ])
        #expect(AboutCatalog.skills.count == 3)
        #expect(Set(AboutCatalog.skills.map(\.id)).count == 3)
    }

    @Test func privacyPolicyURL() {
        #expect(AboutCatalog.privacyPolicyURL.absoluteString == "https://github.com/EmeraldPi/spotter/blob/main/PRIVACY.md")
    }

    @Test func everyResourceIsReachable() {
        let reachable = Set(AboutCatalog.disclosures.flatMap(\.licenses)).union([.spotter, .gpl3])
        #expect(reachable == Set(LicenseResource.allCases))
        #expect(LicenseResource.allCases.count == 9)
        #expect(Set(LicenseResource.allCases.map(\.filename)).count == 9)
        #expect(LicenseResource.allCases.allSatisfy { !$0.title.isEmpty && $0.id == $0.rawValue })
    }
}
