import SpotterModels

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

    /// Query used for 30 s live polls of a single league.
    public static func pollQuery(for league: League) -> LeagueQuery {
        switch (league.sport, league.slug) {
        case (.football, "college-football"): collegeFootball
        case (.basketball, "mens-college-basketball"): menCollegeBasketball
        case (.basketball, "womens-college-basketball"): womenCollegeBasketball
        case (.tennis, _): tennis
        default: LeagueQuery(sport: league.sport, leagueSlug: league.slug)
        }
    }
}
