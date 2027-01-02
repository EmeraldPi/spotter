import SpotterModels

/// Finds tennis channels whose name doesn't say which match they show, such as "US| TENNIS 05 [EVENT ONLY]".
enum TennisChannels {
    private static let tennisWords: Set<String> = ["tennis", "atp", "wta"]
    /// What a name may hold when only its group says tennis ("TC+ 5"); anything else may be a player or another sport.
    private static let plainWords: Set<String> = [
        "tennis", "atp", "wta", "tc", "plus", "event", "events", "only", "court", "feed", "backup", "4k",
    ]

    /// Flat indexes into `channels`, in order.
    static func indexes(in channels: [Channel]) -> [Int] {
        var tennisGroups: [String: Bool] = [:]
        return channels.indices.filter { index in
            let channel = channels[index]
            let group = channel.group ?? ""
            let groupIsTennis: Bool
            if let known = tennisGroups[group] {
                groupIsTennis = known
            } else {
                groupIsTennis = !tennisWords.isDisjoint(with: MatchText.tokens(group))
                tennisGroups[group] = groupIsTennis
            }
            let tokens = MatchText.tokens(channel.name)
            let nameIsTennis = !tennisWords.isDisjoint(with: tokens)
            guard groupIsTennis || nameIsTennis, !TournamentPhrases.namesMatchup(tokens), GuideMatcher.replayWords.isDisjoint(with: tokens),
                !hasDateOrTime(channel.name)
            else { return false }
            if nameIsTennis { return true }
            return groupIsTennis
                && tokens.allSatisfy { plainWords.contains($0) || MatchText.isStopword($0) || Int($0) != nil }
        }
    }

    /// A date or clock time ("12/02", "2:00pm") means the channel is set up for one particular match.
    private static func hasDateOrTime(_ name: String) -> Bool {
        let scalars = Array(name.unicodeScalars)
        func isDigit(_ index: Int) -> Bool { ("0"..."9").contains(scalars[index]) }
        return scalars.indices.dropFirst().dropLast().contains {
            (scalars[$0] == ":" || scalars[$0] == "/") && isDigit($0 - 1) && isDigit($0 + 1)
        }
    }
}
