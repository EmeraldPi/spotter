import SpotterModels

/// A (sport, competition slug) pair, used for per-league scoreboard eligibility.
public struct ScoreboardLeagueKey: Sendable, Hashable {
    public let sport: Sport
    public let slug: String

    public init(sport: Sport, slug: String) {
        self.sport = sport
        self.slug = slug
    }
}

public enum LeagueCatalog {
    private static let collegeFootball = LeagueQuery(
        sport: .football, leagueSlug: "college-football", endpoint: .siteScoreboard, dates: .perDay)
    private static let menCollegeBasketball = LeagueQuery(
        sport: .basketball, leagueSlug: "mens-college-basketball", groups: "50")
    private static let womenCollegeBasketball = LeagueQuery(
        sport: .basketball, leagueSlug: "womens-college-basketball", groups: "50")
    private static let tennis = LeagueQuery(sport: .tennis, leagueSlug: nil, dates: .perDay)

    /// 11 queries, 13 requests. Racing and golf are deferred; football/basketball have no discovery (HTTP 400).
    public static let defaultQueries: [LeagueQuery] = [
        LeagueQuery(sport: .soccer, leagueSlug: nil),
        LeagueQuery(sport: .hockey, leagueSlug: nil),
        LeagueQuery(sport: .baseball, leagueSlug: nil),
        LeagueQuery(sport: .mma, leagueSlug: nil),
        LeagueQuery(sport: .football, leagueSlug: "nfl"),
        collegeFootball,
        LeagueQuery(sport: .basketball, leagueSlug: "nba"),
        LeagueQuery(sport: .basketball, leagueSlug: "wnba"),
        menCollegeBasketball,
        womenCollegeBasketball,
        tennis,
    ]

    /// Leagues validated for single-day site-scoreboard planning (`ScheduleRequestPlanner`).
    ///
    /// Central and reversible: a league is planned onto the site endpoint only while listed here.
    /// Contains college football (site/v2 single-date route already proven in production),
    /// men's college basketball (#08 pilot: #02 found the site scoreboard first on 143/143
    /// matched post-start scores), and from #09 the remaining verified basketball, football,
    /// hockey and baseball leagues. Removing a key is the one-switch rollback to that
    /// league's original poll query, independent of hero scheduling. Every other slug stays OFF
    /// (planner falls back to the original poll query) until individually validated. Discovery
    /// (`defaultQueries`) is unaffected either way — in particular the sport-wide soccer
    /// header discovery query stays exactly as it was.
    ///
    /// #09 scope: slugs are spelled exactly as in `defaultQueries` or in recorded fixture
    /// league entries (`header-hockey-discovery.json` for nhl/men's/women's college hockey,
    /// `personalized-baseball-offseason.json` for mlb) — no invented slugs. PWHL, college
    /// baseball, the World Baseball Classic and the Dominican winter league have no
    /// in-repo catalog slug/league entry and stay OFF as excluded-unproven (see the #09
    /// odd doc); tennis/MMA are hard-excluded by the planner.
    ///
    /// #10 scope: the four ticket-verified soccer slugs join the set — `eng.1`,
    /// `eng.league_cup`, `esp.copa_del_rey`, `col.copa`. Provenance: `eng.1` is spelled in
    /// the baseline/personalized fixtures; `esp.copa_del_rey` and `col.copa` were
    /// live-sampled in the #02 research (Sevilla–Cartagena `401938072` FT-Pens ticks;
    /// Colombia `soccer2_colcopa`); `eng.league_cup` rests on the #10 ticket's
    /// verified-slug list (parent record, no in-repo evidence). Eligibility keys
    /// match decoder-emitted league slugs dynamically, so a slug with no live game is inert.
    /// Every other soccer slug (e.g. `uefa.champions_league`) keeps its original header
    /// poll query — still no sport-wide wildcard.
    ///
    /// #16 scope: the 39 swept-and-passing soccer slugs from the Athena #06 Swift replay
    /// (211/211 events decoded, 211/211 merges accepted, 0 FAIL) that were not yet enabled
    /// join the set individually — 31 under the explicit `.utc` policy plus the 8
    /// slate-date cohort slugs (`aus.1`, `aus.w.1`, `crc.1`, `hon.1`, `jpn.1`, `mex.w.1`,
    /// `slv.1`, `usa.1`) under an explicit `.eastern` policy (route (b): their
    /// 00:00–04:00Z kickoffs file on the preceding Eastern slate date in the sweep
    /// payloads — 9/9 events Eastern-dated — which the `.utc` primary + strictly-inside-2h
    /// adjacency would miss for 7 of the 9; see the #16 odd doc for the per-slug table).
    /// `eng.league_cup`/`esp.copa_del_rey` stay enabled untouched (no #06 sweep row).
    /// Excluded-unproven slugs (`concacaf.nations.league`, `uefa.nations`,
    /// `fifa.friendly`, `uefa.champions_league`, `usa.usl.1`, `mex.1`, `gua.1`) stay OFF.
    public static let siteScoreboardEligibleLeagues: Set<ScoreboardLeagueKey> = [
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
        // #16 swept-and-passing non-cohort slugs (`.utc` policy below; Athena #06).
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
        // #16 slate-date cohort (`.eastern` policy below; route (b), see #16 odd doc).
        ScoreboardLeagueKey(sport: .soccer, slug: "aus.1"),
        ScoreboardLeagueKey(sport: .soccer, slug: "aus.w.1"),
        ScoreboardLeagueKey(sport: .soccer, slug: "crc.1"),
        ScoreboardLeagueKey(sport: .soccer, slug: "hon.1"),
        ScoreboardLeagueKey(sport: .soccer, slug: "jpn.1"),
        ScoreboardLeagueKey(sport: .soccer, slug: "mex.w.1"),
        ScoreboardLeagueKey(sport: .soccer, slug: "slv.1"),
        ScoreboardLeagueKey(sport: .soccer, slug: "usa.1"),
    ]

    /// Slate-date policy per league/sport for single-day site queries. Declared per league so
    /// enabling a slug never silently inherits a midnight convention.
    ///
    /// - US leagues (NFL, NBA, WNBA, NCAA basketball, college football, NHL, men's/women's
    ///   college hockey, MLB; other hockey/baseball/MMA slugs by sport default): Eastern
    ///   slate — a 02:00Z start belongs to the preceding Eastern date. (#09 verified the
    ///   hockey/baseball default against the #06 table; the enabled slugs are now declared
    ///   explicitly so they never silently inherit a midnight convention.)
    /// - Soccer and tennis: UTC date (no US slate; header paths for tennis stay unchanged),
    ///   EXCEPT the #16 slate-date cohort below.
    /// - #16 cohort soccer (`aus.1`, `aus.w.1`, `crc.1`, `hon.1`, `jpn.1`, `mex.w.1`,
    ///   `slv.1`, `usa.1`): Eastern slate — in the Athena #06 sweep payloads their
    ///   00:00–04:00Z kickoffs file on the preceding Eastern date (9/9 sampled cohort
    ///   events; Eastern filing matches 211/211 sweep events vs 202/211 UTC), and the
    ///   planner's `.utc` primary + strictly-inside-2h adjacency misses 7 of those 9
    ///   instants. Explicit per slug so enabling never silently inherits a convention;
    ///   a missed site date degrades to the bounded header fallback, never to data loss.
    ///   Deviation from the #16 ticket's literal "explicit `.utc` case per slug" wording
    ///   is recorded in the #16 odd doc (parent scope item 2, route (b)).
    public static func scoreboardDatePolicy(sport: Sport, slug: String?) -> ScoreboardDatePolicy {
        switch (sport, slug) {
        case (.football, "college-football"), (.football, "nfl"),
             (.basketball, "nba"), (.basketball, "wnba"),
             (.basketball, "mens-college-basketball"), (.basketball, "womens-college-basketball"),
             (.hockey, "nhl"), (.hockey, "mens-college-hockey"), (.hockey, "womens-college-hockey"),
             (.baseball, "mlb"):
            .eastern
        case (.soccer, "eng.1"), (.soccer, "eng.league_cup"),
             (.soccer, "esp.copa_del_rey"), (.soccer, "col.copa"),
             // #16 non-cohort rollout slugs: explicit `.utc` (same result as the sport
             // default below, declared so enabling never silently inherits it).
             (.soccer, "arg.2"), (.soccer, "arg.trofeo_de_la_campeones"),
             (.soccer, "bel.1"), (.soccer, "caf.champions"), (.soccer, "caf.confed"),
             (.soccer, "club.friendly"), (.soccer, "eng.2"), (.soccer, "eng.3"),
             (.soccer, "eng.4"), (.soccer, "eng.5"), (.soccer, "eng.w.1"),
             (.soccer, "esp.1"), (.soccer, "esp.2"), (.soccer, "esp.copa_de_la_reina"),
             (.soccer, "fra.coupe_de_france"), (.soccer, "fra.w.1"),
             (.soccer, "ger.1"), (.soccer, "ger.2"), (.soccer, "gre.1"), (.soccer, "ind.2"),
             (.soccer, "ita.1"), (.soccer, "ita.2"), (.soccer, "ksa.1"),
             (.soccer, "ned.1"), (.soccer, "ned.2"), (.soccer, "ned.w.1"),
             (.soccer, "por.1"), (.soccer, "rsa.1"):
            .utc
        case (.soccer, "sco.1"), (.soccer, "sco.2"), (.soccer, "tur.1"):
            .utc
        case (.soccer, "aus.1"), (.soccer, "aus.w.1"), (.soccer, "crc.1"),
             (.soccer, "hon.1"), (.soccer, "jpn.1"), (.soccer, "mex.w.1"),
             (.soccer, "slv.1"), (.soccer, "usa.1"):
            // #16 route (b): slate-date cohort files on the preceding Eastern date.
            .eastern
        case (.soccer, _), (.tennis, _):
            .utc
        default:
            .eastern
        }
    }

    /// Query used for 30 s live polls of a single league.
    public static func pollQuery(for league: League) -> LeagueQuery {
        pollQuery(sport: league.sport, leagueSlug: league.slug)
    }

    /// Diagnostic query for one planned single-day site request (`ScheduleRequestPlan.Request`).
    /// Targeted execution always uses the plan's explicit URL; the query's `dates` field is
    /// never handed to `ScheduleRequestBuilder` on that path (a builder range would not be a
    /// single-day site request), it only identifies the row in diagnostics/store bookkeeping.
    public static func siteScoreboardQuery(sport: Sport, slug: String) -> LeagueQuery {
        LeagueQuery(sport: sport, leagueSlug: slug, endpoint: .siteScoreboard)
    }

    /// Query used for 30 s live polls, by sport and optional competition slug.
    /// A nil slug is the sport-wide poll (tennis keeps its per-day query).
    public static func pollQuery(sport: Sport, leagueSlug: String?) -> LeagueQuery {
        switch (sport, leagueSlug) {
        case (.football, "college-football"): collegeFootball
        case (.basketball, "mens-college-basketball"): menCollegeBasketball
        case (.basketball, "womens-college-basketball"): womenCollegeBasketball
        case (.tennis, _): tennis
        default: LeagueQuery(sport: sport, leagueSlug: leagueSlug)
        }
    }
}
