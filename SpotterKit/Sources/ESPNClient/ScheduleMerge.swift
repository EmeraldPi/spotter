import Foundation
import SpotterModels

/// Pure merge rules for combining cached games with freshly fetched ones.
public enum ScheduleMerge {
    /// Fresh games plus cached games covered by a failed query (and not already fresh), sorted by start date.
    /// This is the trusted full-discovery path with no targeted-coverage context: fresh copies replace
    /// cached ones wholesale — legitimate schedule changes (new orientation, moved kickoff, dropped
    /// game) apply — except that a non-final copy never revives a confirmed final (#05 D2). Callers
    /// that track poll acceptance use `mergingDiscovery` instead so accepted targeted play and
    /// covered omissions are reconciled by request generation.
    public static func mergingPartialResult(cached: [Game], result: ScheduleFetchResult) -> [Game] {
        mergingDiscovery(cached: cached, result: result, now: Date(timeIntervalSince1970: 0))
    }

    /// Full discovery reconciled against accepted targeted (poll) coverage, per event.
    ///
    /// `discoveryGeneration` is the store's request counter value when this discovery fetch started;
    /// `targetedAcceptedAfterGeneration[id]` is that counter's value when a poll last accepted play
    /// for the event. A discovery that started before that acceptance carries older play: the
    /// accepted status/scores survive while discovery metadata (identity, broadcasts, start date)
    /// still applies, and unrelated events update wholesale. A discovery that started after the
    /// acceptance is the correction path and replaces play wholesale — except that a confirmed
    /// final is terminal: only a corrected final may replace it, never a live/scheduled/unknown
    /// copy. A final discovery copy always progresses over a non-final accepted copy.
    ///
    /// A cached game omitted by a successful discovery is retained only while it has targeted
    /// coverage (accepted, or pending in an in-flight poll) and is still active at `now`
    /// (live within its sport ceiling, or scheduled inside the poll window); expiry and genuine
    /// removals still drop it. Games covered by a failed query are kept as before.
    public static func mergingDiscovery(
        cached: [Game], result: ScheduleFetchResult, now: Date,
        targetedAccepted: [String: Game] = [:], targetedAcceptedAfterGeneration: [String: Int] = [:],
        discoveryGeneration: Int = 0, pendingTargetedIDs: Set<String> = []
    ) -> [Game] {
        let freshIDs = Set(result.games.map(\.id))
        let superseded = supersededEventIDs(by: result.games)
        let cachedByID = Dictionary(cached.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var reconciled: [Game] = result.games.map { discovery in
            guard let cachedGame = cachedByID[discovery.id] else { return discovery }
            return reconciledDiscovery(
                cached: cachedGame, discovery: discovery, now: now, targetedAccepted: targetedAccepted,
                targetedAcceptedAfterGeneration: targetedAcceptedAfterGeneration,
                discoveryGeneration: discoveryGeneration)
        }
        let kept = cached.filter { game in
            guard !freshIDs.contains(game.id), !superseded.contains(game.id) else { return false }
            if result.failedQueries.contains(where: { covers($0, game) }) { return true }
            let covered = targetedAccepted[game.id] != nil || pendingTargetedIDs.contains(game.id)
            return covered && isActiveForRetention(game, at: now)
        }
        reconciled += kept
        return sorted(reconciled)
    }

    private static func reconciledDiscovery(
        cached: Game, discovery: Game, now: Date, targetedAccepted: [String: Game],
        targetedAcceptedAfterGeneration: [String: Int], discoveryGeneration: Int
    ) -> Game {
        // A confirmed final is terminal (#05 D2): stale live/pre/unknown copies keep its play
        // while discovery metadata still applies; a corrected final replaces it below.
        if cached.status.state == .final, discovery.status.state != .final {
            return mergingLiveUpdate(cached: discovery, incoming: cached) ?? cached
        }
        // Targeted play accepted after this discovery started wins over its older play.
        // A final discovery copy still progresses over a non-final accepted copy. Finals sit
        // outside the retention window, but accepted-final vs discovery-final is still decided
        // by generation: the newer accepted final keeps its play.
        if let accepted = targetedAccepted[cached.id],
            let acceptedAfter = targetedAcceptedAfterGeneration[cached.id],
            acceptedAfter >= discoveryGeneration,
            !(discovery.status.state == .final && accepted.status.state != .final),
            isActiveForRetention(cached, at: now)
                || (accepted.status.state == .final && discovery.status.state == .final)
        {
            if let merged = mergingLiveUpdate(cached: discovery, incoming: accepted) { return merged }
            // The identity merge can still reject (e.g. it refuses live→scheduled): the accepted
            // play then carries explicitly onto the discovery identity/metadata instead of
            // falling back to the stored copy and losing the discovery entirely. Only a genuine
            // identity mismatch (league/team keys) leaves discovery wholesale.
            return carryingAcceptedPlay(discovery: discovery, accepted: accepted) ?? discovery
        }
        return discovery
    }

    /// Accepted status/scores (mapped by team key) carried on the discovery game's identity and
    /// metadata: league, start date, names, broadcasts, orientation and competitor fields come
    /// from discovery, filled from the accepted copy only where discovery lacks them. Returns nil
    /// when the two copies genuinely describe different fixtures (league or team-key mismatch),
    /// in which case there is no safe identity to carry the accepted play onto. Identity is the
    /// key set itself (#07): matching distinct key sets carry even when a teamID is empty — the
    /// empty slot is identified by elimination — while a one-sided empty teamID changes the set
    /// and stays a mismatch.
    private static func carryingAcceptedPlay(discovery: Game, accepted: Game) -> Game? {
        guard discovery.id == accepted.id,
            discovery.league.id == accepted.league.id,
            discovery.home.key != discovery.away.key,
            accepted.home.key != accepted.away.key,
            Set([discovery.home.key, discovery.away.key]) == Set([accepted.home.key, accepted.away.key])
        else { return nil }
        let acceptedByKey = Dictionary(
            uniqueKeysWithValues: [accepted.home, accepted.away].map { ($0.key, $0) })
        func carried(_ competitor: Competitor) -> Competitor {
            let acceptedCompetitor = acceptedByKey[competitor.key]
            // Scheduled accepted play keeps its own (usually nil) scores — a live discovery
            // score must not manufacture a pre-game score. Otherwise the accepted score adopts
            // by team key, falling back to discovery's only when accepted has no valid score.
            let score = accepted.status.state == .scheduled
                ? acceptedCompetitor?.score
                : (adoptableScore(acceptedCompetitor?.score, sport: discovery.league.sport) ?? competitor.score)
            return Competitor(
                key: competitor.key,
                displayName: competitor.displayName.isEmpty
                    ? (acceptedCompetitor?.displayName ?? competitor.displayName) : competitor.displayName,
                shortName: competitor.shortName.isEmpty
                    ? (acceptedCompetitor?.shortName ?? competitor.shortName) : competitor.shortName,
                abbreviation: competitor.abbreviation.isEmpty
                    ? (acceptedCompetitor?.abbreviation ?? competitor.abbreviation) : competitor.abbreviation,
                location: competitor.location ?? acceptedCompetitor?.location,
                colorHex: competitor.colorHex ?? acceptedCompetitor?.colorHex,
                alternateColorHex: competitor.alternateColorHex ?? acceptedCompetitor?.alternateColorHex,
                logoURL: competitor.logoURL ?? acceptedCompetitor?.logoURL,
                logoDarkURL: competitor.logoDarkURL ?? acceptedCompetitor?.logoDarkURL,
                score: score,
                isHome: competitor.isHome)
        }
        return Game(
            id: discovery.id, league: discovery.league, startDate: discovery.startDate,
            name: discovery.name.isEmpty ? accepted.name : discovery.name,
            shortName: discovery.shortName.isEmpty ? accepted.shortName : discovery.shortName,
            status: accepted.status,
            away: carried(discovery.away), home: carried(discovery.home),
            broadcasts: discovery.broadcasts.isEmpty ? accepted.broadcasts : discovery.broadcasts)
    }

    /// Whether an omitted cached game is still inside the retention window at `now`:
    /// believed live within its sport ceiling, or scheduled inside the poll window
    /// (up to 6 h ago through 15 minutes ahead). Finals and expired games never retain.
    private static func isActiveForRetention(_ game: Game, at now: Date) -> Bool {
        switch game.status.state {
        case .live:
            game.isLive(at: now)
        case .scheduled:
            game.startDate >= now.addingTimeInterval(-6 * 3600)
                && game.startDate <= now.addingTimeInterval(15 * 60)
        case .final, .unknown:
            false
        }
    }

    /// Replaces cached games with polled ones by id, appends new ones, keeps the rest; sorted by start date.
    /// Existing games go through `mergingLiveUpdate`, so a poll updates play without redefining the fixture.
    public static func mergingPoll(cached: [Game], polled: [Game]) -> [Game] {
        mergingPollWithCoverage(cached: cached, polled: polled).games
    }

    /// `mergingPoll` plus which polled ids were accepted. Coverage is acceptance, not presence:
    /// an id whose `mergingLiveUpdate` returned nil (wrong league/teams, duplicate/missing keys,
    /// `.unknown` state, a reopened final) is reported uncovered so the store can count it as a
    /// completed-poll miss instead of a reset (#05). Newly appended ids count as covered.
    public static func mergingPollWithCoverage(cached: [Game], polled: [Game]) -> PollMergeResult {
        var byID: [String: Game] = [:]
        var coveredIDs: Set<String> = []
        var uncoveredIDs: Set<String> = []
        let superseded = supersededEventIDs(by: polled)
        for game in cached where !superseded.contains(game.id) { byID[game.id] = game }
        for game in polled {
            guard let existing = byID[game.id] else {
                byID[game.id] = game
                coveredIDs.insert(game.id)
                continue
            }
            // Uncovered updates (wrong league/teams, a reopened final, an unparsable state) leave the
            // stored game untouched instead of freshening the wrong fixture.
            if let merged = mergingLiveUpdate(cached: existing, incoming: game) {
                byID[game.id] = merged
                coveredIDs.insert(game.id)
            } else {
                uncoveredIDs.insert(game.id)
            }
        }
        return PollMergeResult(games: sorted(Array(byID.values)), coveredIDs: coveredIDs, uncoveredIDs: uncoveredIDs)
    }

    /// One reusable pure merge for a live update of an existing team game.
    ///
    /// Valid only when event id and league match and both sides carry the same two distinct team
    /// keys (matching key sets are the identity, empty teamID included — see `carryingAcceptedPlay`;
    /// #07); anything else returns `nil` (uncovered) so the caller keeps the stored game. A valid
    /// update adopts state/clock and scores together — each score mapped by team key, so reversed
    /// home/away in the payload cannot swap scores — while discovery orientation and identity are
    /// kept: names, logos (light and dark), colors, network broadcasts and ordering come from the
    /// cached game unless it lacks them, and a payload that lacks a score keeps the cached one.
    /// While the merged state is still scheduled, scores are never adopted from missing cached ones,
    /// so a scoreboard 0–0 cannot manufacture a visible pre-game score. Orientation changes and
    /// final reopening belong to full discovery (`mergingDiscovery`), which still never revives a
    /// confirmed final with a non-final copy.
    public static func mergingLiveUpdate(cached: Game, incoming: Game) -> Game? {
        guard cached.id == incoming.id,
            cached.league.id == incoming.league.id,
            cached.home.key != cached.away.key,
            incoming.home.key != incoming.away.key,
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
            away: mergedCompetitor(cached: cached.away, incomingByKey: incomingByKey, adoptScores: adoptScores, sport: cached.league.sport),
            home: mergedCompetitor(cached: cached.home, incomingByKey: incomingByKey, adoptScores: adoptScores, sport: cached.league.sport),
            broadcasts: cached.broadcasts.isEmpty ? incoming.broadcasts : cached.broadcasts)
    }

    /// An incoming score that is nil, empty/whitespace-only, or non-numeric junk ("N/A", "abc")
    /// is missing data (#05 carried advisory, verifier advisory 3): the cached score survives
    /// while clock/status still adopt. A valid score is a trimmed numeric form — digits with an
    /// optional leading minus and at most one decimal point — matching the decoder conventions
    /// (integer strings, decimals tolerated). Tennis scores are set lines instead ("3-6 7-6(7-5)"): every
    /// set must be well formed, or the whole line counts as missing.
    private static func adoptableScore(_ score: String?, sport: Sport) -> String? {
        guard let score else { return nil }
        let trimmed = score.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if sport == .tennis,
            trimmed.split(whereSeparator: \.isWhitespace).allSatisfy({
                $0.wholeMatch(of: /[0-9]{1,2}-[0-9]{1,2}(?:\([0-9]{1,2}(?:-[0-9]{1,2})?\))?/) != nil
            })
        {
            return trimmed
        }
        var sawDigit = false
        var sawDot = false
        for (offset, character) in trimmed.enumerated() {
            switch character {
            case "0"..."9": sawDigit = true
            case ".":
                guard !sawDot else { return nil }
                sawDot = true
            case "-":
                guard offset == 0 else { return nil }
            default:
                return nil
            }
        }
        return sawDigit ? trimmed : nil
    }

    /// Cached competitor identity with only the score (by team key) adopted from the live payload;
    /// empty/nil cached fields are filled from the matching incoming competitor, never erased by it.
    private static func mergedCompetitor(
        cached: Competitor, incomingByKey: [TeamKey: Competitor], adoptScores: Bool, sport: Sport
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
            score: adoptScores ? (adoptableScore(incoming?.score, sport: sport) ?? cached.score) : cached.score,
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

    /// The outcome of a coverage-aware poll merge: merged games plus the accepted/uncovered
    /// polled ids (see `mergingPollWithCoverage`).
    public struct PollMergeResult: Sendable {
        public let games: [Game]
        public let coveredIDs: Set<String>
        public let uncoveredIDs: Set<String>

        public init(games: [Game], coveredIDs: Set<String>, uncoveredIDs: Set<String>) {
            self.games = games
            self.coveredIDs = coveredIDs
            self.uncoveredIDs = uncoveredIDs
        }
    }

    private static func sorted(_ games: [Game]) -> [Game] {
        games.sorted { ($0.startDate, $0.id) < ($1.startDate, $1.id) }
    }
}
