import Foundation
import SpotterModels
import Testing

@testable import ESPNClient

@Suite struct PersonalizedLabelTests {
    let soccer = LeagueQuery(sport: .soccer, leagueSlug: nil, endpoint: .personalized)
    static let base = "https://site.api.espn.com/apis/personalized/v2/scoreboard/header"
    static let canonical =
        "site.api.espn.com/apis/personalized/v2/scoreboard/header?sport=soccer&dates=20261116-20261119&limit=500"

    private func label(_ string: String, _ query: LeagueQuery? = nil) -> ScheduleRequestLabel? {
        guard let url = URL(string: string) else { return nil }
        return ScheduleRequestLabel(url: url, query: query ?? soccer)
    }

    @Test func builtURLGetsCanonicalLabel() throws {
        let url = try #require(
            ScheduleRequestBuilder.urls(for: soccer, now: ScheduleRequestBuilderTests.noon, calendar: ScheduleRequestBuilderTests.newYork).first)
        #expect(ScheduleRequestLabel(url: url, query: soccer)?.text == Self.canonical)
    }

    @Test func personalizedLabelRejectsSpoofs() {
        let ok = "sport=soccer&dates=20261116-20261119&limit=500"
        #expect(label("\(Self.base)?\(ok)")?.text == Self.canonical)
        let rejected = [
            "https://evil.example/apis/personalized/v2/scoreboard/header?\(ok)",
            "https://site.api.espn.com.evil/apis/personalized/v2/scoreboard/header?\(ok)",
            "https://site.web.api.espn.com/apis/personalized/v2/scoreboard/header?\(ok)",
            "http://site.api.espn.com/apis/personalized/v2/scoreboard/header?\(ok)",
            "https://user:pw@site.api.espn.com/apis/personalized/v2/scoreboard/header?\(ok)",
            "https://site.api.espn.com:8443/apis/personalized/v2/scoreboard/header?\(ok)",
            "https://site.api.espn.com/apis/personalized/v2/scoreboard/header/extra?\(ok)",
            "https://site.api.espn.com/apis/personalized/v2/scoreboard?\(ok)",
            "https://site.api.espn.com/x/apis/personalized/v2/scoreboard/header?\(ok)",
            // Curated no-sport variant and mismatched/duplicate fields.
            "\(Self.base)?dates=20261116-20261119&limit=500",
            "\(Self.base)?sport=hockey&dates=20261116-20261119&limit=500",
            "\(Self.base)?sport=soccer&sport=soccer&dates=20261116-20261119&limit=500",
            "\(Self.base)?sport=soccer&dates=20261116&dates=20261117&limit=500",
            "\(Self.base)?sport=soccer&dates=20261116-20261119&limit=500&limit=500",
            "\(Self.base)?sport=soccer&league=eng.1&dates=20261116-20261119&limit=500",
            "\(Self.base)?sport=soccer&dates=20261116-20261119&limit=500&league=",
            // Limit and dates shape.
            "\(Self.base)?sport=soccer&dates=20261116-20261119&limit=5000",
            "\(Self.base)?sport=soccer&dates=20261116-20261119&limit=abc",
            "\(Self.base)?sport=soccer&dates=20261116-20261119&limit=",
            "\(Self.base)?sport=soccer&dates=20261116-20261119",
            "\(Self.base)?sport=soccer&dates=2026-11-16&limit=500",
            "\(Self.base)?sport=soccer&dates=20261116-20261119-20261120&limit=500",
            "\(Self.base)?sport=soccer&dates=SECRET&limit=500",
            "\(Self.base)?sport=soccer&limit=500",
        ]
        for string in rejected { #expect(label(string) == nil, "\(string)") }
        // A league-scoped personalized query never validates.
        let scoped = LeagueQuery(sport: .soccer, leagueSlug: "eng.1", endpoint: .personalized)
        #expect(label("\(Self.base)?\(ok)", scoped) == nil)
        // An address from the wrong endpoint never validates as personalized.
        #expect(label("https://site.web.api.espn.com/apis/v2/scoreboard/header?\(ok)") == nil)
    }

    @Test func personalizedLabelAcceptsSingleDayAndShortLimit() {
        #expect(
            label("\(Self.base)?sport=soccer&dates=20261116&limit=50")?.text
                == "site.api.espn.com/apis/personalized/v2/scoreboard/header?sport=soccer&dates=20261116&limit=50")
    }

    @Test func personalizedLabelDropsExtraParameters() {
        let text = label("\(Self.base)?sport=soccer&dates=20261116-20261119&limit=500&token=SECRET&groups=50&x=y")?.text
        #expect(text == Self.canonical)
        #expect(text?.contains("SECRET") == false)
    }

    @Test func headerAndScoreboardLabelsUnchangedByPersonalizedBranch() {
        let header = LeagueQuery(sport: .soccer, leagueSlug: nil)
        let url = URL(string: "https://site.web.api.espn.com/apis/v2/scoreboard/header?sport=soccer&dates=20261116-20261119&limit=500")!
        #expect(
            ScheduleRequestLabel(url: url, query: header)?.text
                == "site.web.api.espn.com/apis/v2/scoreboard/header?sport=soccer&dates=20261116-20261119")
        // A personalized address is not a header address.
        let personalized = URL(string: "\(Self.base)?sport=soccer&dates=20261116-20261119&limit=500")!
        #expect(ScheduleRequestLabel(url: personalized, query: header) == nil)
    }
}
