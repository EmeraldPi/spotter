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

    /// #16 soccer rollout slugs: the 31 swept-and-passing non-cohort slugs enabled under the
    /// explicit `.utc` policy (Athena #06 sweep verdicts, enumerated in the #16 odd doc).
    static let soccerUTCSlugs = [
        "eng.1", "eng.league_cup", "esp.copa_del_rey", "col.copa",
        "arg.2", "arg.trofeo_de_la_campeones", "bel.1", "caf.champions", "caf.confed",
        "club.friendly", "eng.2", "eng.3", "eng.4", "eng.5", "eng.w.1", "esp.1", "esp.2",
        "esp.copa_de_la_reina", "fra.coupe_de_france", "fra.w.1", "ger.1", "ger.2", "gre.1",
        "ind.2", "ita.1", "ita.2", "ksa.1", "ned.1", "ned.2", "ned.w.1", "por.1", "rsa.1",
        "sco.1", "sco.2", "tur.1",
    ]

    /// #16 slate-date cohort: swept slugs whose 00:00–04:00Z kickoffs file on the preceding
    /// Eastern slate date in the sweep payloads (9 events, all ET-dated; see #16 odd doc).
    /// Enabled under an explicit `.eastern` policy instead of `.utc` (route (b)).
    static let soccerEasternCohortSlugs = [
        "aus.1", "aus.w.1", "crc.1", "hon.1", "jpn.1", "mex.w.1", "slv.1", "usa.1",
    ]

    /// #09 rollout + #10 soccer + #16 soccer rollout: the eligible set is exactly the ten
    /// verified slugs from #09 plus 43 soccer keys — the four ticket-verified slugs from #10
    /// (`eng.1`, `eng.league_cup`, `esp.copa_del_rey`, `col.copa`), the 31 additional
    /// swept-and-passing slugs from Athena #06 enabled under `.utc`, and the 8 slate-date
    /// cohort slugs enabled under `.eastern` (#16 route (b); per-slug provenance in the
    /// #16 odd doc). Tennis, MMA, PWHL, college baseball, World Baseball Classic, the
    /// Dominican winter league and every excluded-unproven soccer slug
    /// (`concacaf.nations.league`, `uefa.nations`, `fifa.friendly`,
    /// `uefa.champions_league`, `usa.usl.1`, `mex.1`, `gua.1`) stay OFF.
    /// Discovery is unchanged (sport-wide soccer header in `defaultQueries`).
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
            ScoreboardLeagueKey(sport: .soccer, slug: "eng.1"),
            ScoreboardLeagueKey(sport: .soccer, slug: "eng.league_cup"),
            ScoreboardLeagueKey(sport: .soccer, slug: "esp.copa_del_rey"),
            ScoreboardLeagueKey(sport: .soccer, slug: "col.copa"),
            ScoreboardLeagueKey(sport: .soccer, slug: "arg.2"),
            ScoreboardLeagueKey(sport: .soccer, slug: "arg.trofeo_de_la_campeones"),
            ScoreboardLeagueKey(sport: .soccer, slug: "bel.1"),
            ScoreboardLeagueKey(sport: .soccer, slug: "caf.champions"),
            ScoreboardLeagueKey(sport: .soccer, slug: "caf.confed"),
            ScoreboardLeagueKey(sport: .soccer, slug: "club.friendly"),
            ScoreboardLeagueKey(sport: .soccer, slug: "eng.2"),
            ScoreboardLeagueKey(sport: .soccer, slug: "eng.3"),
            ScoreboardLeagueKey(sport: .soccer, slug: "eng.4"),
            ScoreboardLeagueKey(sport: .soccer, slug: "eng.5"),
            ScoreboardLeagueKey(sport: .soccer, slug: "eng.w.1"),
            ScoreboardLeagueKey(sport: .soccer, slug: "esp.1"),
            ScoreboardLeagueKey(sport: .soccer, slug: "esp.2"),
            ScoreboardLeagueKey(sport: .soccer, slug: "esp.copa_de_la_reina"),
            ScoreboardLeagueKey(sport: .soccer, slug: "fra.coupe_de_france"),
            ScoreboardLeagueKey(sport: .soccer, slug: "fra.w.1"),
            ScoreboardLeagueKey(sport: .soccer, slug: "ger.1"),
            ScoreboardLeagueKey(sport: .soccer, slug: "ger.2"),
            ScoreboardLeagueKey(sport: .soccer, slug: "gre.1"),
            ScoreboardLeagueKey(sport: .soccer, slug: "ind.2"),
            ScoreboardLeagueKey(sport: .soccer, slug: "ita.1"),
            ScoreboardLeagueKey(sport: .soccer, slug: "ita.2"),
            ScoreboardLeagueKey(sport: .soccer, slug: "ksa.1"),
            ScoreboardLeagueKey(sport: .soccer, slug: "ned.1"),
            ScoreboardLeagueKey(sport: .soccer, slug: "ned.2"),
            ScoreboardLeagueKey(sport: .soccer, slug: "ned.w.1"),
            ScoreboardLeagueKey(sport: .soccer, slug: "por.1"),
            ScoreboardLeagueKey(sport: .soccer, slug: "rsa.1"),
            ScoreboardLeagueKey(sport: .soccer, slug: "sco.1"),
            ScoreboardLeagueKey(sport: .soccer, slug: "sco.2"),
            ScoreboardLeagueKey(sport: .soccer, slug: "tur.1"),
            ScoreboardLeagueKey(sport: .soccer, slug: "aus.1"),
            ScoreboardLeagueKey(sport: .soccer, slug: "aus.w.1"),
            ScoreboardLeagueKey(sport: .soccer, slug: "crc.1"),
            ScoreboardLeagueKey(sport: .soccer, slug: "hon.1"),
            ScoreboardLeagueKey(sport: .soccer, slug: "jpn.1"),
            ScoreboardLeagueKey(sport: .soccer, slug: "mex.w.1"),
            ScoreboardLeagueKey(sport: .soccer, slug: "slv.1"),
            ScoreboardLeagueKey(sport: .soccer, slug: "usa.1"),
        ])
        #expect(LeagueCatalog.siteScoreboardEligibleLeagues.count == 53)
        #expect(LeagueCatalog.siteScoreboardEligibleLeagues.filter { $0.sport == .soccer }.count == 43)
        let discovery = LeagueCatalog.defaultQueries.first { $0.leagueSlug == "mens-college-basketball" }
        #expect(discovery?.sport == .basketball)
        #expect(discovery?.endpoint == .header && discovery?.dates == .range && discovery?.groups == "50")
    }

    /// #10 + #16: the 35 non-cohort enabled soccer slugs resolve to the UTC slate policy
    /// (#06 soccer=.utc, unchanged for them) — a start just after UTC midnight belongs to
    /// the new UTC date, not the preceding US evening — and the sport-wide header
    /// discovery query is untouched.
    @Test func enabledSoccerLeaguesUseUTCSlatePolicy() {
        for slug in Self.soccerUTCSlugs {
            #expect(LeagueCatalog.scoreboardDatePolicy(sport: .soccer, slug: slug) == .utc, "\(slug) .utc")
            #expect(LeagueCatalog.siteScoreboardEligibleLeagues.contains(ScoreboardLeagueKey(sport: .soccer, slug: slug)), "\(slug) eligible")
        }
        let discovery = LeagueCatalog.defaultQueries.first { $0.sport == .soccer }
        #expect(discovery?.leagueSlug == nil && discovery?.endpoint == .header && discovery?.dates == .range)
    }

    /// #16 route (b): the 8 slate-date cohort slugs resolve to the Eastern slate policy —
    /// in the sweep payloads their 00:00–04:00Z kickoffs file on the preceding Eastern
    /// date (9/9 events; Eastern filing matches 211/211 sweep events vs 202/211 for UTC),
    /// so an explicit `.eastern` case per cohort slug covers the sampled instants that
    /// the `.utc` primary + 2h adjacency misses (pinned in ScheduleRequestPlanningTests).
    @Test func slateCohortSoccerLeaguesUseEasternSlatePolicy() {
        for slug in Self.soccerEasternCohortSlugs {
            #expect(LeagueCatalog.scoreboardDatePolicy(sport: .soccer, slug: slug) == .eastern, "\(slug) .eastern")
            #expect(LeagueCatalog.siteScoreboardEligibleLeagues.contains(ScoreboardLeagueKey(sport: .soccer, slug: slug)), "\(slug) eligible")
        }
    }

    /// #16 negative controls at the catalog seam: excluded-unproven soccer slugs stay OFF
    /// (header-only), and tennis/MMA keys are never eligible by default.
    @Test func excludedSoccerSlugsStayOffSiteScoreboardByDefault() {
        for slug in ["concacaf.nations.league", "uefa.nations", "fifa.friendly", "uefa.champions_league", "usa.usl.1", "mex.1", "gua.1"] {
            #expect(!LeagueCatalog.siteScoreboardEligibleLeagues.contains(ScoreboardLeagueKey(sport: .soccer, slug: slug)), "\(slug) off")
            // Every excluded slug's bounded fallback remains its original header poll query
            // (the `pollQuery` default branch), asserted for the full excluded set here.
            let fallback = LeagueCatalog.pollQuery(sport: .soccer, leagueSlug: slug)
            #expect(fallback == LeagueQuery(sport: .soccer, leagueSlug: slug, endpoint: .header, dates: .range), "\(slug) header fallback")
        }
        #expect(!LeagueCatalog.siteScoreboardEligibleLeagues.contains(ScoreboardLeagueKey(sport: .tennis, slug: "atp")))
        #expect(!LeagueCatalog.siteScoreboardEligibleLeagues.contains(ScoreboardLeagueKey(sport: .mma, slug: "ufc")))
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
