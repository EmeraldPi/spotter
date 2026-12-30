import SpotterAbout
import Testing
@testable import SpotterTV

@Suite struct TVSettingsDetailTests {
    @Test(arguments: TVSettingsItem.allCases)
    func everyRowOpensAScreenThatKeepsItsSymbolAndTitle(item: TVSettingsItem) {
        #expect(item.detail.item == item)
        #expect(item.detail.title == item.title)
    }

    @Test func nestedAboutScreensKeepTheAboutSymbolAndShowTheirOwnTitle() throws {
        let disclosure = try #require(AboutCatalog.disclosures.first)
        let opened = TVSettingsDetail.shared(.disclosure(id: disclosure.id))
        #expect(opened.item == .about)
        #expect(opened.title == disclosure.title)

        let license = TVSettingsDetail.shared(.license(resource: .spotter))
        #expect(license.item == .about)
        #expect(license.title == LicenseResource.spotter.title)
    }

    @Test func aboutListsKeepTheAboutSymbolAndShowTheirOwnTitle() {
        #expect(TVSettingsDetail.components.item == .about)
        #expect(TVSettingsDetail.components.title == "Open-Source Components")
        #expect(TVSettingsDetail.credits.item == .about)
        #expect(TVSettingsDetail.credits.title == "Development Credits")
    }

    @Test func diagnosticsScreensKeepTheDiagnosticsSymbolAndShowTheirOwnTitle() {
        let feed = ScheduleDiagnosticFeed(id: "a", title: "Soccer", status: .ok, summary: "1 game", gameCount: 1, parts: [])
        let screens: [(TVSettingsDetail, String)] = [
            (.scheduleFeeds, "Schedule Feeds"), (.liveScores, "Live Scores"),
            (.shared(.diagnosticLog), "Activity Log"), (.shared(.diagnosticFeed(feed)), "Soccer"),
        ]
        for (screen, title) in screens {
            #expect(screen.item == .diagnostics)
            #expect(screen.title == title)
        }
    }

    @Test func unknownDisclosureFallsBackToAbout() {
        #expect(TVSettingsDetail.shared(.disclosure(id: "missing")).title == "About")
    }
}
