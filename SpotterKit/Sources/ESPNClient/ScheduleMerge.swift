import SpotterModels

/// Pure merge rules for combining cached games with freshly fetched ones.
public enum ScheduleMerge {
    /// Fresh games plus cached games covered by a failed query (and not already fresh), sorted by start date.
    /// This is the trusted full-discovery path: fresh copies replace cached ones wholesale, so a
    /// legitimate schedule change (new orientation, moved kickoff, dropped game) is never blocked.
    public static func mergingPartialResult(cached: [Game], result: ScheduleFetchResult) -> [Game] {
        let freshIDs = Set(result.games.map(\.id))
        let superseded = supersededEventIDs(by: result.games)
        let kept = cached.filter { game in
            !freshIDs.contains(game.id) && !superseded.contains(game.id) && result.failedQueries.contains { covers($0, game) }
        }
        return sorted(result.games + kept)
    }

    /// Replaces cached games with polled ones by id, appends new ones, keeps the rest; sorted by start date.
    /// Existing games go through `mergingLiveUpdate`, so a poll updates play without redefining the fixture.
    public static func mergingPoll(cached: [Game], polled: [Game]) -> [Game] {
        var byID: [String: Game] = [:]
        let superseded = supersededEventIDs(by: polled)
        for game in cached where !superseded.contains(game.id) { byID[game.id] = game }
        for game in polled {
            guard let existing = byID[game.id] else {
                byID[game.id] = game
                continue
            }
            // Uncovered updates (wrong league/teams, a reopened final, an unparsable state) leave the
            // stored game untouched instead of freshening the wrong fixture.
            if let merged = mergingLiveUpdate(cached: existing, incoming: game) {
                byID[game.id] = merged
            }
        }
        return sorted(Array(byID.values))
    }

    /// One reusable pure merge for a live update of an existing team game.
    ///
    /// Valid only when event id and league match and both sides carry the same two distinct team
    /// keys; anything else returns `nil` (uncovered) so the caller keeps the stored game. A valid
    /// update adopts state/clock and scores together — each score mapped by team key, so reversed
    /// home/away in the payload cannot swap scores — while discovery orientation and identity are
    /// kept: names, logos (light and dark), colors, network broadcasts and ordering come from the
    /// cached game unless it lacks them, and a payload that lacks a score keeps the cached one.
    /// While the merged state is still scheduled, scores are never adopted from missing cached ones,
    /// so a scoreboard 0–0 cannot manufacture a visible pre-game score. Only trusted full discovery
    /// (`mergingPartialResult`) may change orientation or reopen a final.
    public static func mergingLiveUpdate(cached: Game, incoming: Game) -> Game? {
        guard cached.id == incoming.id,
            cached.league.id == incoming.league.id,
            cached.home.key != cached.away.key,
            incoming.home.key != incoming.away.key,
            !cached.home.key.teamID.isEmpty, !cached.away.key.teamID.isEmpty,
            !incoming.home.key.teamID.isEmpty, !incoming.away.key.teamID.isEmpty,
            Set([cached.home.key, cached.away.key]) == Set([incoming.home.key, incoming.away.key]),
            incoming.status.state != .unknown,
            // Only authoritative discovery can reopen a final. Corrected finals still apply.
            !(cached.status.state == .final && incoming.status.state != .final),
            // A scheduled echo must not regress a game already live.
            !(cached.status.state == .live && incoming.status.state == .scheduled)
        else { return nil }
        let incomingByKey = Dictionary(
            uniqueKeysWithValues: [incoming.home, incoming.away].map { ($0.key, $0) })
        let adoptScores = incoming.status.state != .scheduled
        return Game(
            id: cached.id, league: cached.league, startDate: cached.startDate,
            name: cached.name.isEmpty ? incoming.name : cached.name,
            shortName: cached.shortName.isEmpty ? incoming.shortName : cached.shortName,
            status: incoming.status,
            away: mergedCompetitor(cached: cached.away, incomingByKey: incomingByKey, adoptScores: adoptScores),
            home: mergedCompetitor(cached: cached.home, incomingByKey: incomingByKey, adoptScores: adoptScores),
            broadcasts: cached.broadcasts.isEmpty ? incoming.broadcasts : cached.broadcasts)
    }

    /// Cached competitor identity with only the score (by team key) adopted from the live payload;
    /// empty/nil cached fields are filled from the matching incoming competitor, never erased by it.
    private static func mergedCompetitor(
        cached: Competitor, incomingByKey: [TeamKey: Competitor], adoptScores: Bool
    ) -> Competitor {
        let incoming = incomingByKey[cached.key]
        return Competitor(
            key: cached.key,
            displayName: cached.displayName.isEmpty ? (incoming?.displayName ?? cached.displayName) : cached.displayName,
            shortName: cached.shortName.isEmpty ? (incoming?.shortName ?? cached.shortName) : cached.shortName,
            abbreviation: cached.abbreviation.isEmpty
                ? (incoming?.abbreviation ?? cached.abbreviation) : cached.abbreviation,
            location: cached.location ?? incoming?.location,
            colorHex: cached.colorHex ?? incoming?.colorHex,
            alternateColorHex: cached.alternateColorHex ?? incoming?.alternateColorHex,
            logoURL: cached.logoURL ?? incoming?.logoURL,
            logoDarkURL: cached.logoDarkURL ?? incoming?.logoDarkURL,
            score: adoptScores ? (incoming?.score ?? cached.score) : cached.score,
            isHome: cached.isHome)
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
