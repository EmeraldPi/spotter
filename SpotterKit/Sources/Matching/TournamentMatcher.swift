import Foundation
import SpotterModels

/// Weaker tennis matches: text that names the match's tournament but not its players.
enum TournamentMatcher {
    /// Below every match that names both players.
    static let score = 40

    static func nameCandidates(for game: Game, _ tournament: TournamentPhrases, in index: NameIndex) -> [NameCandidate] {
        guard !tournament.phrases.isEmpty else { return [] }
        let lookup = tournament.lookupTokens { index.count(for: [$0]) }
        return index.refs(for: lookup).sorted().compactMap { ref in
            let channel = index.channel(ref)
            let tokens = MatchText.tokens(channel.name)
            guard tournament.appear(in: tokens), !TournamentPhrases.namesMatchup(tokens), !tournament.isReplay(tokens),
                isTennis(Set(tokens).union(MatchText.tokens(channel.group ?? "")), game: game)
            else { return nil }
            return NameCandidate(
                sourceIndex: Int(index.refSources[Int(ref)]), channelIndex: Int(index.refChannels[Int(ref)]), score: score)
        }
    }

    /// One candidate per channel: the listing on air when the match is played (now, once it is live or overdue), or
    /// starting within the hour after.
    static func guideCandidates(
        for game: Game, _ tournament: TournamentPhrases, in index: GuideIndex, now: Date
    ) -> [GuideCandidate] {
        guard !tournament.phrases.isEmpty else { return [] }
        let playedAt = game.status.state == .live ? now : max(now, game.startDate)
        let lower = playedAt.addingTimeInterval(-12 * 3600).timeIntervalSinceReferenceDate
        let upper = playedAt.addingTimeInterval(3600).timeIntervalSinceReferenceDate
        let lookup = tournament.lookupTokens { index.windowCount(for: [$0], from: lower, through: upper) }

        var best: [GuideIndex.ChannelKey: Programme] = [:]
        for ref in index.refs(for: lookup, from: lower, through: upper).sorted() {
            let programme = index.programmes[Int(ref)]
            guard programme.stop > playedAt else { continue }
            let title = MatchText.tokens(programme.title)
            let subtitle = MatchText.tokens(programme.subtitle ?? "")
            let heading = title + subtitle
            guard tournament.appear(in: title) || tournament.appear(in: subtitle),
                !TournamentPhrases.namesMatchup(heading), !tournament.isReplay(heading),
                isTennis(Set(GuideIndex.indexedTokens(programme)), game: game)
            else { continue }
            let key = GuideIndex.ChannelKey(
                sourceIndex: index.programmeSources[Int(ref)], guideChannelID: programme.guideChannelID)
            if let existing = best[key],
                abs(existing.start.timeIntervalSince(playedAt)) <= abs(programme.start.timeIntervalSince(playedAt))
            {
                continue
            }
            best[key] = programme
        }
        return best.flatMap { key, programme in
            (index.channelsByGuide[key] ?? []).map {
                GuideCandidate(sourceIndex: key.sourceIndex, channelIndex: $0, programme: programme, score: score)
            }
        }
    }

    /// Tournament names are ambiguous across sports, so something must say tennis.
    private static func isTennis(_ tokens: Set<String>, game: Game) -> Bool {
        switch SportWords.hint(tokens, sport: game.league.sport, league: game.league) {
        case .conflicting: false
        case .supporting: true
        case .neutral: tokens.contains("court")
        }
    }
}
