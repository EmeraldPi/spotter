import SpotterModels

public enum SportWords {
    private static func baseWords(_ sport: Sport) -> Set<String> {
        switch sport {
        case .football: ["football", "nfl", "ncaaf", "cfb"]
        case .basketball: ["basketball", "nba", "wnba", "ncaab", "cbb"]
        case .hockey: ["hockey", "nhl"]
        case .baseball: ["baseball", "mlb"]
        case .soccer: ["soccer", "football", "futbol", "mls", "uefa", "fifa", "premier", "liga"]
        case .tennis: ["tennis", "atp", "wta"]
        case .mma: ["mma", "ufc"]
        }
    }

    /// Includes the league abbreviation's tokens.
    public static func words(for sport: Sport, league: League) -> Set<String> {
        baseWords(sport).union(MatchText.tokens(league.abbreviation))
    }

    private static func isWomens(_ league: League) -> Bool {
        league.slug.contains("women") || league.slug == "wnba" || league.slug == "wta"
    }

    /// .conflicting when text has a word of another sport and none of this sport's, or a men's/women's word that
    /// disagrees with the league; .supporting when it has one of its own; else .neutral.
    public static func hint(_ tokens: Set<String>, sport: Sport, league: League) -> SportHint {
        let genderConflicts: Set<String> =
            isWomens(league) ? ["men", "mens", "ncaam"] : ["women", "womens", "ncaaw", "wnba"]
        if !tokens.isDisjoint(with: genderConflicts) { return .conflicting }
        if !tokens.isDisjoint(with: words(for: sport, league: league)) { return .supporting }
        let others = Sport.allCases.filter { $0 != sport }.reduce(into: Set<String>()) { $0.formUnion(baseWords($1)) }
        return tokens.isDisjoint(with: others) ? .neutral : .conflicting
    }
}
