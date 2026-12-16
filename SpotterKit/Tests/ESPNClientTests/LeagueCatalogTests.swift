import Foundation
import SpotterModels
import Testing

@testable import ESPNClient

@Suite struct LeagueCatalogTests {
    @Test func defaultCatalogIsThirteenRequests() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/New_York")!
        #expect(LeagueCatalog.defaultQueries.count == 11)
        let total = LeagueCatalog.defaultQueries
            .map { ScheduleRequestBuilder.urls(for: $0, now: Date(), calendar: calendar).count }
            .reduce(0, +)
        #expect(total == 13)
    }

    @Test func pollQueryMapping() {
        let eng = LeagueCatalog.pollQuery(
            for: League(id: "soccer/eng.1", sport: .soccer, slug: "eng.1", name: "EPL", abbreviation: "EPL"))
        #expect(eng == LeagueQuery(sport: .soccer, leagueSlug: "eng.1", endpoint: .header, dates: .range))

        let cfb = LeagueCatalog.pollQuery(
            for: League(
                id: "football/college-football", sport: .football, slug: "college-football", name: "CFB",
                abbreviation: "CFB"))
        #expect(cfb.endpoint == .siteScoreboard)
        #expect(cfb.dates == .perDay)

        let atp = LeagueCatalog.pollQuery(
            for: League(id: "tennis/atp", sport: .tennis, slug: "atp", name: "ATP", abbreviation: "ATP"))
        #expect(atp == LeagueQuery(sport: .tennis, leagueSlug: nil, endpoint: .header, dates: .perDay))
    }

    /// #08: the pilot adds only men's college basketball to the eligible set; discovery is
    /// unchanged (the NCAAM discovery query stays the header range with `groups=50`).
    @Test func siteScoreboardEligibilityDefaults() {
        #expect(LeagueCatalog.siteScoreboardEligibleLeagues == [
            ScoreboardLeagueKey(sport: .football, slug: "college-football"),
            ScoreboardLeagueKey(sport: .basketball, slug: "mens-college-basketball"),
        ])
        let discovery = LeagueCatalog.defaultQueries.first { $0.leagueSlug == "mens-college-basketball" }
        #expect(discovery?.sport == .basketball)
        #expect(discovery?.endpoint == .header && discovery?.dates == .range && discovery?.groups == "50")
    }
}
