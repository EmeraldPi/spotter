import Foundation
import Matching
import SpotterFeed
import SpotterModels

/// Manual local search over the two-day schedule and the user's channels.
///
/// Four match tiers, best first:
/// 1. a primary name equals the trimmed query (`localizedStandardCompare`);
/// 2. a primary name contains the whole trimmed query (`localizedStandardContains`);
/// 3. every query token equals or prefixes some token of a permitted non-group field;
/// 4. (channels only) the group text is needed to satisfy the query.
///
/// Schedule and channel work are independent so a score-only update never rescans channels. The `…OffMain`
/// functions are explicitly `@concurrent`; a plain `nonisolated async` function would run on the caller's actor.
public enum SearchEngine {
    public static let teamLimit = 20
    public static let gameLimit = 30
    public static let channelLimit = 50

    /// How often the channel and schedule scans poll for cancellation.
    static let cancellationStride = 256

    /// Trimmed, case- and diacritic-folded query. Internal whitespace and punctuation are kept, so queries that
    /// rank differently (`"A & M"` versus `"A M"`) never share a cache key.
    public static func normalizedQuery(_ query: String) -> String {
        query.trimmingCharacters(in: .whitespacesAndNewlines)
            .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
    }

    // MARK: Composition

    public static func search(
        _ query: String, snapshot: SearchSnapshot, now: Date, calendar: Calendar
    ) throws -> SearchResults {
        try Task.checkCancellation()
        let schedule = try searchSchedule(query, games: snapshot.games, now: now, calendar: calendar)
        try Task.checkCancellation()
        let channels = try searchChannels(query, snapshot: snapshot)
        return SearchResults(
            teams: schedule.teams, games: schedule.games, channels: channels.channels,
            hasMoreTeams: schedule.hasMoreTeams, hasMoreGames: schedule.hasMoreGames,
            hasMoreChannels: channels.hasMoreChannels)
    }

    @concurrent
    public static func searchOffMain(
        _ query: String, snapshot: SearchSnapshot, now: Date, calendar: Calendar
    ) async throws -> SearchResults {
        try search(query, snapshot: snapshot, now: now, calendar: calendar)
    }

    @concurrent
    public static func searchScheduleOffMain(
        _ query: String, games: [Game], now: Date, calendar: Calendar
    ) async throws -> SearchResults {
        try searchSchedule(query, games: games, now: now, calendar: calendar)
    }

    @concurrent
    public static func searchChannelsOffMain(_ query: String, snapshot: SearchSnapshot) async throws -> SearchResults {
        try searchChannels(query, snapshot: snapshot)
    }

    // MARK: Schedule

    public static func searchSchedule(
        _ query: String, games: [Game], now: Date, calendar: Calendar
    ) throws -> SearchResults {
        try Task.checkCancellation()
        guard let matcher = QueryMatcher(query) else { return .empty }

        let window = windowGames(games, now: now, calendar: calendar)
        try Task.checkCancellation()

        let teams = try rankedTeams(window, matcher: matcher, now: now)
        try Task.checkCancellation()
        let matchedGames = try rankedGames(window, matcher: matcher, now: now)

        return SearchResults(
            teams: Array(teams.prefix(teamLimit)), games: Array(matchedGames.prefix(gameLimit)),
            hasMoreTeams: teams.count > teamLimit, hasMoreGames: matchedGames.count > gameLimit)
    }

    /// Today's and tomorrow's feed games (live carry-over included), first occurrence of each `Game.id` wins.
    private static func windowGames(_ games: [Game], now: Date, calendar: Calendar) -> [Game] {
        let combined =
            HomeFeedBuilder.games(games, on: .today, now: now, calendar: calendar)
            + HomeFeedBuilder.games(games, on: .tomorrow, now: now, calendar: calendar)
        var seen = Set<String>()
        return combined.filter { seen.insert($0.id).inserted }
    }

    private static func byStart(_ a: Game, _ b: Game) -> Bool { (a.startDate, a.id) < (b.startDate, b.id) }

    /// An expired raw-live game ranks with `.unknown`: it is no longer believed to be in progress.
    private static func stateRank(_ game: Game, now: Date) -> Int {
        switch game.status.state {
        case .live: game.isLive(at: now) ? 0 : 3
        case .scheduled: 1
        case .final: 2
        case .unknown: 3
        }
    }

    private struct TeamAccumulator {
        var next: (game: Game, competitor: Competitor)?
        var latestFinal: (game: Game, competitor: Competitor)?
        var earliest: (game: Game, competitor: Competitor)
    }

    private static func rankedTeams(_ window: [Game], matcher: QueryMatcher, now: Date) throws -> [TeamSearchResult] {
        var accumulators: [TeamKey: TeamAccumulator] = [:]
        for (index, game) in window.enumerated() {
            if index % cancellationStride == 0 { try Task.checkCancellation() }
            for competitor in [game.away, game.home] {
                let candidate = (game: game, competitor: competitor)
                guard var accumulator = accumulators[competitor.key] else {
                    accumulators[competitor.key] = TeamAccumulator(
                        next: isNextGameEligible(game, now: now) ? candidate : nil,
                        latestFinal: game.status.state == .final ? candidate : nil,
                        earliest: candidate)
                    continue
                }
                if game.status.state == .final {
                    if let current = accumulator.latestFinal {
                        if byStart(current.game, game) { accumulator.latestFinal = candidate }
                    } else {
                        accumulator.latestFinal = candidate
                    }
                }
                if byStart(game, accumulator.earliest.game) { accumulator.earliest = candidate }
                if isNextGameEligible(game, now: now) {
                    if let current = accumulator.next {
                        if isBetterNext(game, than: current.game, now: now) { accumulator.next = candidate }
                    } else {
                        accumulator.next = candidate
                    }
                }
                accumulators[competitor.key] = accumulator
            }
        }

        var hits: [(tier: Int, result: TeamSearchResult)] = []
        for (index, accumulator) in accumulators.values.enumerated() {
            if index % cancellationStride == 0 { try Task.checkCancellation() }
            let chosen = accumulator.next ?? accumulator.earliest
            let competitor = chosen.competitor
            guard
                let tier = matcher.tier(
                    primary: [competitor.displayName, competitor.shortName],
                    tokenFields: [competitor.displayName, competitor.shortName, competitor.abbreviation, competitor.location])
            else { continue }
            let team = FavoriteTeam(
                key: competitor.key, displayName: competitor.displayName, abbreviation: competitor.abbreviation)
            hits.append(
                (
                    tier,
                    TeamSearchResult(
                        team: team, league: chosen.game.league,
                        nextGame: accumulator.next?.game,
                        latestFinalGame: accumulator.next == nil ? accumulator.latestFinal?.game : nil)
                ))
        }
        return hits.sorted { a, b in
            if a.tier != b.tier { return a.tier < b.tier }
            let order = a.result.team.displayName.localizedStandardCompare(b.result.team.displayName)
            if order != .orderedSame { return order == .orderedAscending }
            return (a.result.team.key.leagueID, a.result.team.key.teamID)
                < (b.result.team.key.leagueID, b.result.team.key.teamID)
        }.map(\.result)
    }

    /// Live games, and scheduled games that have not started yet. Final and unknown states never qualify.
    private static func isNextGameEligible(_ game: Game, now: Date) -> Bool {
        switch game.status.state {
        case .live: game.isLive(at: now)
        case .scheduled: game.startDate >= now
        case .final, .unknown: false
        }
    }

    /// Live beats scheduled; ties by `(startDate, id)`.
    private static func isBetterNext(_ game: Game, than other: Game, now: Date) -> Bool {
        let a = stateRank(game, now: now), b = stateRank(other, now: now)
        return a != b ? a < b : byStart(game, other)
    }

    private static func rankedGames(_ window: [Game], matcher: QueryMatcher, now: Date) throws -> [Game] {
        var hits: [(tier: Int, game: Game)] = []
        for (index, game) in window.enumerated() {
            if index % cancellationStride == 0 { try Task.checkCancellation() }
            let competitors = [game.away, game.home]
            var primary = [game.name, game.shortName]
            var fields: [String?] = [game.name, game.shortName, game.league.name, game.league.abbreviation]
            for competitor in competitors {
                primary.append(competitor.displayName)
                primary.append(competitor.shortName)
                fields.append(competitor.displayName)
                fields.append(competitor.shortName)
                fields.append(competitor.abbreviation)
                fields.append(competitor.location)
            }
            if let tier = matcher.tier(primary: primary, tokenFields: fields) { hits.append((tier, game)) }
        }
        return hits.sorted { a, b in
            if a.tier != b.tier { return a.tier < b.tier }
            let ra = stateRank(a.game, now: now), rb = stateRank(b.game, now: now)
            if ra != rb { return ra < rb }
            return byStart(a.game, b.game)
        }.map(\.game)
    }

    // MARK: Channels

    public static func searchChannels(_ query: String, snapshot: SearchSnapshot) throws -> SearchResults {
        try Task.checkCancellation()
        guard let matcher = QueryMatcher(query) else { return .empty }

        // Four bounded buffers in traversal (source priority, then playlist) order. Counting hits instead of
        // collecting them keeps memory bounded however many channels match.
        var buffers: [[ChannelSearchResult]] = [[], [], [], []]
        var totalHits = 0
        var seen = Set<ChannelID>()
        var scanned = 0

        for source in snapshot.sources {
            try Task.checkCancellation()
            for channel in source.channels {
                scanned += 1
                if scanned % cancellationStride == 0 { try Task.checkCancellation() }
                guard seen.insert(channel.id).inserted else { continue }
                guard let tier = matcher.channelTier(channel) else { continue }
                totalHits += 1
                if buffers[tier - 1].count < channelLimit {
                    buffers[tier - 1].append(ChannelSearchResult(channel: channel, sourceName: source.name))
                }
            }
        }
        try Task.checkCancellation()
        return SearchResults(
            channels: Array(buffers.joined().prefix(channelLimit)), hasMoreChannels: totalHits > channelLimit)
    }
}

/// A trimmed query and its retained tokens; shared by every ranked section.
private struct QueryMatcher {
    private static let connectors: Set<String> = ["vs", "v", "at"]

    let trimmed: String
    let tokens: [String]
    /// Case- and diacritic-folded query: `localizedStandardCompare` still orders case variants apart.
    private let folded: String

    /// `nil` for a blank query.
    init?(_ query: String) {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        self.trimmed = trimmed
        folded = trimmed.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
        let all = MatchText.tokens(trimmed)
        let content = all.filter { !Self.connectors.contains($0) }
        tokens = content.count >= 2 ? content : all
    }

    /// Tier 1, 2 or 3 for a team or game; `nil` when nothing matches.
    func tier(primary: [String], tokenFields: [String?]) -> Int? {
        if let primaryTier = primaryTier(primary) { return primaryTier }
        return tokensMatch(in: tokenFields) ? 3 : nil
    }

    /// Tier 1–4 for a channel; `nil` when nothing matches. Name and `tvgName` are primary; only the group can
    /// lift a channel into tier 4, so group-dependent hits never outrank primary-name hits.
    func channelTier(_ channel: Channel) -> Int? {
        if let primaryTier = primaryTier([channel.name, channel.tvgName]) { return primaryTier }
        if tokensMatch(in: [channel.name, channel.tvgName]) { return 3 }
        guard let group = channel.group, !group.isEmpty else { return nil }
        if group.localizedStandardContains(trimmed) { return 4 }
        return tokensMatch(in: [channel.name, channel.tvgName, group]) ? 4 : nil
    }

    private func primaryTier(_ names: [String?]) -> Int? {
        var contains = false
        for name in names {
            guard let name, !name.isEmpty, name.localizedStandardContains(trimmed) else { continue }
            if name.localizedStandardCompare(trimmed) == .orderedSame
                || name.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil) == folded
            {
                return 1
            }
            contains = true
        }
        return contains ? 2 : nil
    }

    /// Every query token equals or prefixes some field token. An empty token list never matches.
    private func tokensMatch(in fields: [String?]) -> Bool {
        guard !tokens.isEmpty else { return false }
        var candidate: [String] = []
        for field in fields {
            guard let field, !field.isEmpty else { continue }
            candidate += MatchText.tokens(field)
        }
        guard !candidate.isEmpty else { return false }
        return tokens.allSatisfy { query in candidate.contains { $0.hasPrefix(query) } }
    }
}
