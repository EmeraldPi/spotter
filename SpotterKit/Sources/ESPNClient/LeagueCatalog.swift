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
    /// (`defaultQueries`) is unaffected either way.
    ///
    /// #09 scope: slugs are spelled exactly as in `defaultQueries` or in recorded fixture
    /// league entries (`header-hockey-discovery.json` for nhl/men's/women's college hockey,
    /// `personalized-baseball-offseason.json` for mlb) — no invented slugs. PWHL, college
    /// baseball, the World Baseball Classic and the Dominican winter league have no
    /// in-repo catalog slug/league entry and stay OFF as excluded-unproven (see the #09
    /// odd doc); soccer stays OFF for #10; tennis/MMA are hard-excluded by the planner.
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
    ]

    /// Slate-date policy per league/sport for single-day site queries. Declared per league so
    /// enabling a slug never silently inherits a midnight convention.
    ///
    /// - US leagues (NFL, NBA, WNBA, NCAA basketball, college football, NHL, men's/women's
    ///   college hockey, MLB; other hockey/baseball/MMA slugs by sport default): Eastern
    ///   slate — a 02:00Z start belongs to the preceding Eastern date. (#09 verified the
    ///   hockey/baseball default against the #06 table; the enabled slugs are now declared
    ///   explicitly so they never silently inherit a midnight convention.)
    /// - Soccer and tennis: UTC date (no US slate; header paths for tennis stay unchanged).
    public static func scoreboardDatePolicy(sport: Sport, slug: String?) -> ScoreboardDatePolicy {
        switch (sport, slug) {
        case (.football, "college-football"), (.football, "nfl"),
             (.basketball, "nba"), (.basketball, "wnba"),
             (.basketball, "mens-college-basketball"), (.basketball, "womens-college-basketball"),
             (.hockey, "nhl"), (.hockey, "mens-college-hockey"), (.hockey, "womens-college-hockey"),
             (.baseball, "mlb"):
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
