import Foundation
import SpotterModels

public enum GuideMatcher {
    private static let replayWords: Set<String> = [
        "replay", "encore", "classic", "classics", "rerun", "reair", "highlights", "rewind", "condensed",
    ]

    /// One candidate per channel (its best programme).
    public static func candidates(for game: Game, in index: GuideIndex, now: Date) -> [GuideCandidate] {
        let league = game.league
        let isLong = league.sport == .mma || league.sport == .tennis
        let span: TimeInterval = isLong ? 8 * 3600 : 4 * 3600
        let gameStart = game.startDate
        let windowStart = gameStart.addingTimeInterval(-30 * 60)
        let windowEnd = gameStart.addingTimeInterval(span)

        let awayPhrases = TeamPhrases(game.away, league: league)
        let homePhrases = TeamPhrases(game.home, league: league)
        let awayKeys = keyTokens(awayPhrases)
        let homeKeys = keyTokens(homePhrases)
        guard !awayKeys.isEmpty, !homeKeys.isEmpty else { return [] }

        let lower = gameStart.addingTimeInterval(-4 * 3600).timeIntervalSinceReferenceDate
        let upper = windowEnd.timeIntervalSinceReferenceDate
        let awayCount = index.windowCount(for: awayKeys, from: lower, through: upper)
        let homeCount = index.windowCount(for: homeKeys, from: lower, through: upper)
        let (smallKeys, largeKeys) = awayCount <= homeCount ? (awayKeys, homeKeys) : (homeKeys, awayKeys)
        let verified = index.refs(for: smallKeys, from: lower, through: upper)
            .filter { index.carries($0, anyOf: largeKeys) }
        guard !verified.isEmpty else { return [] }

        var best: [GuideIndex.ChannelKey: [Int: GuideCandidate]] = [:]
        for ref in verified.sorted() {
            let programme = index.programmes[Int(ref)]
            guard programme.stop > now, programme.stop > windowStart, programme.start <= windowEnd else { continue }
            guard
                let score = score(
                    programme, game: game, away: awayPhrases, home: homePhrases, isLong: isLong)
            else { continue }
            let sourceIndex = index.programmeSources[Int(ref)]
            let key = GuideIndex.ChannelKey(sourceIndex: sourceIndex, guideChannelID: programme.guideChannelID)
            for channelIndex in index.channelsByGuide[key] ?? [] {
                let candidate = GuideCandidate(
                    sourceIndex: sourceIndex, channelIndex: channelIndex, programme: programme, score: score)
                if let existing = best[key]?[channelIndex], !beats(candidate, existing, gameStart: gameStart) { continue }
                best[key, default: [:]][channelIndex] = candidate
            }
        }
        return best.values.flatMap(\.values).sorted {
            ($1.score, $0.sourceIndex, $0.channelIndex) < ($0.score, $1.sourceIndex, $1.channelIndex)
        }
    }

    private static func beats(_ new: GuideCandidate, _ old: GuideCandidate, gameStart: Date) -> Bool {
        if new.score != old.score { return new.score > old.score }
        return abs(new.programme.start.timeIntervalSince(gameStart)) < abs(old.programme.start.timeIntervalSince(gameStart))
    }

    /// For each phrase its first indexable token, plus the abbreviation: a team is present in a programme only if
    /// the programme carries one of these.
    private static func keyTokens(_ team: TeamPhrases) -> Set<String> {
        var result = Set<String>()
        for phrase in team.phrases {
            if let token = phrase.first(where: { !MatchText.isStopword($0) }) { result.insert(token) }
        }
        if let abbreviation = team.abbreviation { result.insert(abbreviation) }
        return result
    }

    private static func score(
        _ programme: Programme, game: Game, away: TeamPhrases, home: TeamPhrases, isLong: Bool
    ) -> Int? {
        let titleTokens = MatchText.tokens(programme.title)
        let detailTokens = MatchText.tokens(
            (programme.subtitle ?? "") + " " + MatchText.firstSentence(programme.summary ?? ""))
        let strength: TeamPhraseMatcher.Strength
        switch (
            TeamPhraseMatcher.match(titleTokens, away: away, home: home),
            TeamPhraseMatcher.match(detailTokens, away: away, home: home)
        ) {
        case (.named?, _), (_, .named?): strength = .named
        case (.abbreviationOnly?, _), (_, .abbreviationOnly?): strength = .abbreviationOnly
        default: return nil
        }

        let categoryTokens = programme.categories.flatMap(MatchText.tokens)
        let hint = SportWords.hint(
            Set(titleTokens).union(detailTokens).union(categoryTokens), sport: game.league.sport, league: game.league)
        if hint == .conflicting { return nil }

        var score = 100
        if strength == .abbreviationOnly { score -= 20 }
        if hint == .supporting { score += 15 }
        if titleTokens.contains("live") { score += 10 }
        if !replayWords.isDisjoint(with: Set(titleTokens).union(detailTokens)) { score -= 60 }

        let offset = programme.start.timeIntervalSince(game.startDate)
        // Merged cards/sessions: any start from the game start to 3 h after it is on time; beyond that, measure
        // from the nearer edge of that range.
        let delta =
            isLong
            ? (offset < 0 ? -offset : max(0, offset - 3 * 3600))
            : abs(offset)
        score -= min(30, Int(delta / 60) / 8)
        return score
    }
}
