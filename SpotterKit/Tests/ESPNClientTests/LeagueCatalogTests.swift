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

    /// #09 rollout: the eligible set is exactly the ten verified slugs (college football and
    /// NCAAM from #06/#08 plus NFL, NBA, WNBA, NCAAW, NHL, both college hockey leagues and
    /// MLB). Every slug is spelled as it appears in `defaultQueries` or a recorded fixture
    /// league entry — no invented slugs; soccer (#10), tennis, MMA, PWHL, college baseball,
    /// World Baseball Classic and the Dominican winter league stay OFF (see the #09 odd doc).
    /// Discovery is unchanged (NCAAM/NCAAW discovery queries stay header range + `groups=50`).
    @Test func siteScoreboardEligibilityDefaults() {
        #expect(LeagueCatalog.siteScoreboardEligibleLeagues == [
            ScoreboardLeagueKey(sport: .football, slug: "college-football"),
            ScoreboardLeagueKey(sport: .football, slug: "nfl"),
            ScoreboardLeagueKey(sport: .basketball, slug: "nba"),
            ScoreboardLeagueKey(sport: .basketball, slug: "wnba"),
            ScoreboardLeagueKey(sport: .basketball, slug: "mens-college-basketball"),
            ScoreboardLeagueKey(sport: .basketball, slug: "womens-college-basketball"),
            ScoreboardLeagueKey(sport: .hockey, slug: "nhl"),
            ScoreboardLeagueKey(sport: .hockey, slug: "mens-college-hockey"),
            ScoreboardLeagueKey(sport: .hockey, slug: "womens-college-hockey"),
            ScoreboardLeagueKey(sport: .baseball, slug: "mlb"),
        ])
        let discovery = LeagueCatalog.defaultQueries.first { $0.leagueSlug == "mens-college-basketball" }
        #expect(discovery?.sport == .basketball)
        #expect(discovery?.endpoint == .header && discovery?.dates == .range && discovery?.groups == "50")
    }

    /// #09: every enabled hockey/baseball slug resolves to the Eastern slate policy (the #06
    /// sport-default `.eastern`), never the soccer/tennis UTC policy.
    @Test func enabledHockeyAndBaseballLeaguesUseEasternSlatePolicy() {
        #expect(LeagueCatalog.scoreboardDatePolicy(sport: .hockey, slug: "nhl") == .eastern)
        #expect(LeagueCatalog.scoreboardDatePolicy(sport: .hockey, slug: "mens-college-hockey") == .eastern)
        #expect(LeagueCatalog.scoreboardDatePolicy(sport: .hockey, slug: "womens-college-hockey") == .eastern)
        #expect(LeagueCatalog.scoreboardDatePolicy(sport: .baseball, slug: "mlb") == .eastern)
        #expect(LeagueCatalog.scoreboardDatePolicy(sport: .football, slug: "nfl") == .eastern)
        #expect(LeagueCatalog.scoreboardDatePolicy(sport: .basketball, slug: "wnba") == .eastern)
        #expect(LeagueCatalog.scoreboardDatePolicy(sport: .basketball, slug: "womens-college-basketball") == .eastern)
    }
}
