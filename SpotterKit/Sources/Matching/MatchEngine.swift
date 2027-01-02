import Foundation
import SpotterModels

public enum MatchEngine {
    public static func match(
        _ games: [Game], index: MatchIndex, overrides: MatchOverrides, now: Date
    ) -> [String: GameMatches] {
        var pinsByNetwork: [String: [NetworkPin]] = [:]
        for pin in overrides.pins { pinsByNetwork[pin.networkKey, default: []].append(pin) }
        var excluded: [String: Set<ChannelID>] = [:]
        for exclusion in overrides.exclusions { excluded[exclusion.gameID, default: []].insert(exclusion.channelID) }
        let nameGames = gamesAllowedNameMatches(games)
        let tennisChannels = unassignedTennisChannels(games, index: index)

        var result: [String: GameMatches] = [:]
        for game in games {
            result[game.id] = matches(
                for: game, index: index, pins: pinsByNetwork, excluded: excluded[game.id] ?? [],
                allowName: nameGames.contains(game.id), tennisChannels: tennisChannels, now: now)
        }
        return result
    }

    @concurrent public static func matchOffMain(
        _ games: [Game], index: MatchIndex, overrides: MatchOverrides, now: Date
    ) async -> [String: GameMatches] {
        match(games, index: index, overrides: overrides, now: now)
    }

    @concurrent public static func buildIndexOffMain(_ sources: [SourceContent], revision: Int) async -> MatchIndex {
        MatchIndex(sources: sources, revision: revision)
    }

    /// Tennis channels that name none of the listed tournaments.
    private static func unassignedTennisChannels(_ games: [Game], index: MatchIndex) -> [Int] {
        let tournaments = Set(games.map(TournamentPhrases.init)).filter { !$0.phrases.isEmpty }
        guard !tournaments.isEmpty else { return index.tennisChannels }
        return index.tennisChannels.filter { flat in
            let tokens = MatchText.tokens(index.channels[flat].name)
            return !tournaments.contains { $0.appear(in: tokens) }
        }
    }

    /// Name matches carry no date: when the same pair of teams plays several games, only the earliest non-final one
    /// may take them (none if all are final). Games with a unique pair are always allowed.
    private static func gamesAllowedNameMatches(_ games: [Game]) -> Set<String> {
        struct Pair: Hashable { let a: String; let b: String; let league: String }
        var groups: [Pair: [Game]] = [:]
        for game in games {
            let keys = [game.away.key, game.home.key]
            let ids = keys.map(\.teamID).sorted()
            groups[Pair(a: ids[0], b: ids[1], league: game.away.key.leagueID), default: []].append(game)
        }
        var allowed = Set<String>()
        for group in groups.values {
            if group.count == 1 {
                allowed.insert(group[0].id)
            } else if let first = group.enumerated().filter({ $0.element.status.state != .final })
                .min(by: { ($0.element.startDate, $0.offset) < ($1.element.startDate, $1.offset) })
            {
                allowed.insert(first.element.id)
            }
        }
        return allowed
    }

    private static func matches(
        for game: Game, index: MatchIndex, pins: [String: [NetworkPin]], excluded: Set<ChannelID>, allowName: Bool,
        tennisChannels: [Int], now: Date
    ) -> GameMatches {
        func make(
            _ flat: Int, kind: MatchKind, score: Int, network: NetworkRef? = nil, programme: Programme? = nil,
            pinned: Bool = false, basis: MatchBasis = .teams
        ) -> StreamMatch {
            let source = index.sources[index.sourceIndexes[flat]]
            return StreamMatch(
                channel: index.channels[flat], sourceName: source.sourceName, sourceOrder: source.order, kind: kind,
                score: score, network: network, programme: programme, isPinned: pinned, basis: basis)
        }

        var national: [StreamMatch] = []
        var local: [StreamMatch] = []
        for candidate in index.broadcast.candidates(for: game) {
            let match = make(candidate.channelIndex, kind: .broadcast, score: candidate.score, network: candidate.network)
            if candidate.isNational { national.append(match) } else { local.append(match) }
        }
        var guide = GuideMatcher.candidates(for: game, in: index.guide, now: now).map {
            make(index.offsets[$0.sourceIndex] + $0.channelIndex, kind: .guide, score: $0.score, programme: $0.programme)
        }
        var name: [StreamMatch] = []
        if allowName {
            name = NameMatcher.candidates(for: game, in: index.name).map {
                make(index.offsets[$0.sourceIndex] + $0.channelIndex, kind: .name, score: $0.score)
            }
        }

        // Tournament matches go after the ones naming both players, so `dedupe` keeps the stronger reason.
        let offersTennis = game.league.sport == .tennis && game.status.state != .final
        if offersTennis {
            let tournament = TournamentPhrases(game)
            guide += TournamentMatcher.guideCandidates(for: game, tournament, in: index.guide, now: now).map {
                make(
                    index.offsets[$0.sourceIndex] + $0.channelIndex, kind: .guide, score: $0.score,
                    programme: $0.programme, basis: .tournament)
            }
            name += TournamentMatcher.nameCandidates(for: game, tournament, in: index.name).map {
                make(index.offsets[$0.sourceIndex] + $0.channelIndex, kind: .name, score: $0.score, basis: .tournament)
            }
        }

        // Pins (national first, as the game lists broadcasts).
        var pinnedNational: [StreamMatch] = []
        var pinnedLocal: [StreamMatch] = []
        if !pins.isEmpty {
            for broadcast in game.nationalBroadcasts + game.localBroadcasts {
                guard let network = index.resolver.network(for: broadcast), let networkPins = pins[network.key] else {
                    continue
                }
                for pin in networkPins {
                    guard let flat = index.lookup[pin.channelID],
                        index.channels[flat].sourceID == pin.sourceID, !excluded.contains(pin.channelID)
                    else { continue }
                    let match = make(flat, kind: .broadcast, score: 100, network: network, pinned: true)
                    if broadcast.isNational { pinnedNational.append(match) } else { pinnedLocal.append(match) }
                }
            }
        }

        func visible(_ list: [StreamMatch]) -> [StreamMatch] { list.filter { !excluded.contains($0.id) } }
        national = dedupe(visible(national) + pinnedNational)
        let nationalIDs = Set(national.map(\.id))
        let localAll = dedupe(visible(local) + pinnedLocal)
        // National wins; a pinned local copy lifts the pin onto the national one.
        let pinnedLocalIDs = Set(localAll.filter(\.isPinned).map(\.id))
        for i in national.indices where pinnedLocalIDs.contains(national[i].id) { national[i].isPinned = true }
        local = localAll.filter { !nationalIDs.contains($0.id) }
        guide = dedupe(visible(guide))
        name = dedupe(visible(name))

        // Also-in tags: only for lists where the channel names both teams.
        var kinds: [ChannelID: Set<MatchKind>] = [:]
        for match in national + local { kinds[match.id, default: []].insert(.broadcast) }
        for match in guide where match.basis == .teams { kinds[match.id, default: []].insert(.guide) }
        for match in name where match.basis == .teams { kinds[match.id, default: []].insert(.name) }
        func tag(_ list: [StreamMatch]) -> [StreamMatch] {
            list.map { match in
                var copy = match
                copy.alsoIn = MatchKind.allCases.filter { $0 != match.kind && kinds[match.id]?.contains($0) == true }
                return copy
            }.sorted(by: MatchRanking.ranksAhead)
        }
        var generic: [StreamMatch] = []
        if offersTennis {
            let listed = Set((national + local + guide + name).map(\.id))
            generic = dedupe(visible(tennisChannels.compactMap { flat in
                let channel = index.channels[flat]
                let words = Set(MatchText.tokens(channel.name)).union(MatchText.tokens(channel.group ?? ""))
                guard !listed.contains(channel.id),
                    SportWords.hint(words, sport: .tennis, league: game.league) != .conflicting
                else { return nil }
                return make(flat, kind: .name, score: 0, basis: .sport)
            }))
        }
        return GameMatches(
            gameID: game.id, national: tag(national), local: tag(local), guide: tag(guide), name: tag(name),
            tennisChannels: generic)
    }

    /// One entry per channel; a pinned duplicate marks the kept one pinned.
    private static func dedupe(_ list: [StreamMatch]) -> [StreamMatch] {
        var positions: [ChannelID: Int] = [:]
        var result: [StreamMatch] = []
        for match in list {
            if let position = positions[match.id] {
                if match.isPinned { result[position].isPinned = true }
            } else {
                positions[match.id] = result.count
                result.append(match)
            }
        }
        return result
    }
}
