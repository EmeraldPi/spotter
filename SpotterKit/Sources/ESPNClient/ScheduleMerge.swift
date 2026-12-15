import SpotterModels

/// Pure merge rules for combining cached games with freshly fetched ones.
public enum ScheduleMerge {
    /// Fresh games plus cached games covered by a failed query (and not already fresh), sorted by start date.
    public static func mergingPartialResult(cached: [Game], result: ScheduleFetchResult) -> [Game] {
        let freshIDs = Set(result.games.map(\.id))
        let superseded = supersededEventIDs(by: result.games)
        let kept = cached.filter { game in
            !freshIDs.contains(game.id) && !superseded.contains(game.id) && result.failedQueries.contains { covers($0, game) }
        }
        return sorted(result.games + kept)
    }

    /// Replaces cached games with polled ones by id, appends new ones, keeps the rest; sorted by start date.
    public static func mergingPoll(cached: [Game], polled: [Game]) -> [Game] {
        var byID: [String: Game] = [:]
        let superseded = supersededEventIDs(by: polled)
        for game in cached where !superseded.contains(game.id) { byID[game.id] = game }
        for game in polled {
            // Only authoritative discovery can reopen a final. Corrected finals still replace it.
            if byID[game.id]?.status.state == .final && game.status.state != .final { continue }
            byID[game.id] = game
        }
        return sorted(Array(byID.values))
    }

    /// Event ids replaced by per-match tennis ids (`eventID~competitionID`). A cache written before tennis matches
    /// were split holds the whole tournament day under the plain event id; drop it once the split ids arrive.
    private static func supersededEventIDs(by games: [Game]) -> Set<String> {
        Set(
            games.compactMap { game in
                game.id.firstIndex(of: "~").map { String(game.id[..<$0]) }
            })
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
