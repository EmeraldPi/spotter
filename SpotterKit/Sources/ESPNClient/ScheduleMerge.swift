import SpotterModels

/// Pure merge rules for combining cached games with freshly fetched ones.
public enum ScheduleMerge {
    /// Fresh games plus cached games covered by a failed query (and not already fresh), sorted by start date.
    public static func mergingPartialResult(cached: [Game], result: ScheduleFetchResult) -> [Game] {
        let freshIDs = Set(result.games.map(\.id))
        let kept = cached.filter { game in
            !freshIDs.contains(game.id) && result.failedQueries.contains { covers($0, game) }
        }
        return sorted(result.games + kept)
    }

    /// Replaces cached games with polled ones by id, appends new ones, keeps the rest; sorted by start date.
    public static func mergingPoll(cached: [Game], polled: [Game]) -> [Game] {
        var byID: [String: Game] = [:]
        for game in cached { byID[game.id] = game }
        for game in polled { byID[game.id] = game }
        return sorted(Array(byID.values))
    }

    private static func covers(_ query: LeagueQuery, _ game: Game) -> Bool {
        guard query.sport == game.league.sport else { return false }
        guard let slug = query.leagueSlug else { return true }
        return game.league.slug == slug
    }

    private static func sorted(_ games: [Game]) -> [Game] {
        games.sorted { ($0.startDate, $0.id) < ($1.startDate, $1.id) }
    }
}
