import SpotterModels

public enum NameMatcher {
    /// Pure name check (no date logic). Sorted by score descending, then source and channel index.
    public static func candidates(for game: Game, in index: NameIndex) -> [NameCandidate] {
        let league = game.league
        let away = TeamPhrases(game.away, league: league)
        let home = TeamPhrases(game.home, league: league)
        let awayKeys = keyTokens(away)
        let homeKeys = keyTokens(home)
        guard !awayKeys.isEmpty, !homeKeys.isEmpty else { return [] }

        let (smallKeys, largeKeys) =
            index.count(for: awayKeys) <= index.count(for: homeKeys) ? (awayKeys, homeKeys) : (homeKeys, awayKeys)
        let verified = index.refs(for: smallKeys).filter { index.carries($0, anyOf: largeKeys) }

        var result: [NameCandidate] = []
        for ref in verified {
            let channel = index.channel(ref)
            let nameTokens = MatchText.tokens(channel.name)
            guard let strength = TeamPhraseMatcher.match(nameTokens, away: away, home: home) else { continue }
            let hintTokens = Set(nameTokens).union(MatchText.tokens(channel.group ?? ""))
            let hint = SportWords.hint(hintTokens, sport: league.sport, league: league)
            if hint == .conflicting { continue }

            var score = 100
            if strength == .abbreviationOnly { score -= 20 }
            if hint == .supporting { score += 15 }
            result.append(
                NameCandidate(
                    sourceIndex: Int(index.refSources[Int(ref)]), channelIndex: Int(index.refChannels[Int(ref)]),
                    score: score))
        }
        return result.sorted { ($1.score, $0.sourceIndex, $0.channelIndex) < ($0.score, $1.sourceIndex, $1.channelIndex) }
    }

    /// For each phrase its first indexable token, plus the abbreviation.
    private static func keyTokens(_ team: TeamPhrases) -> Set<String> {
        var result = Set<String>()
        for phrase in team.phrases {
            if let token = phrase.first(where: { !MatchText.isStopword($0) }) { result.insert(token) }
        }
        if let abbreviation = team.abbreviation { result.insert(abbreviation) }
        return result
    }
}
