import SpotterModels

public struct TeamPhrases: Sendable, Hashable {
    /// Token runs, deduplicated; empty runs dropped.
    public let phrases: [[String]]
    /// Single token, nil when excluded.
    public let abbreviation: String?

    public init(_ competitor: Competitor, league: League) {
        let abbreviationTokens = MatchText.tokens(competitor.abbreviation)
        if abbreviationTokens.count == 1, let token = abbreviationTokens.first,
            token.count >= 2, !MatchText.isStopword(token)
        {
            abbreviation = token
        } else {
            abbreviation = nil
        }

        var runs: [[String]] = []
        if league.sport == .tennis || league.sport == .mma {
            for player in competitor.displayName.split(separator: "/") {
                runs += MatchText.tokens(String(player)).filter { $0.count >= 3 && $0.allSatisfy(\.isLetter) }.map { [$0] }
            }
        } else {
            let isCollege = league.slug.hasPrefix("college-") || league.abbreviation.hasPrefix("NCAA")
            let display = MatchText.tokens(competitor.displayName)
            let location = competitor.location.map(MatchText.tokens) ?? []
            let short = MatchText.tokens(competitor.shortName)
            runs.append(display)
            if !location.isEmpty, isCollege || league.sport == .soccer || location == display {
                runs.append(location)
            } else if location.isEmpty, isCollege || league.sport == .soccer {
                runs.append(short)
            }
            let mascot = !location.isEmpty && display.starts(with: location) ? Array(display.dropFirst(location.count)) : []
            if short != location {
                let isMascotOnly = short == mascot || !display.starts(with: short)
                if !(isCollege && isMascotOnly) { runs.append(short) }
            }
            if !isCollege { runs.append(mascot) }
        }
        var seen = Set<[String]>()
        phrases = runs.filter { !$0.isEmpty && seen.insert($0).inserted }
    }
}
