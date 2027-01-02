import SpotterModels

/// The token runs that identify a tennis match's tournament in channel names and guide listings.
struct TournamentPhrases: Sendable, Hashable {
    /// The full name without its "presented by" sponsor, then (for three or more words) without its first word, which
    /// is often a title sponsor ("Mutua Madrid Open"). Empty when the game has no usable tournament name.
    let phrases: [[String]]

    private static let genericWords: Set<String> = [
        "atp", "wta", "tennis", "open", "international", "internationals", "masters", "classic", "cup", "ladies",
        "womens", "mens", "championship", "championships", "tournament", "tour", "finals", "grand", "prix",
    ]
    private static let matchupWords: Set<String> = ["vs", "v", "versus"]
    private static let replayWords = GuideMatcher.replayWords

    init(_ game: Game) {
        guard game.league.sport == .tennis else {
            phrases = []
            return
        }
        var tokens = MatchText.tokens(game.name)
        if let presented = tokens.firstIndex(of: "presented") { tokens.removeSubrange(presented...) }
        tokens.removeAll { $0.count == 4 && Int($0) != nil }
        guard !Self.namesMatchup(tokens), tokens.contains(where: { !Self.genericWords.contains($0) && $0.count > 1 })
        else {
            phrases = []
            return
        }
        let shorter = Array(tokens.dropFirst())
        let keepsShorter = shorter.count >= 2 && (!Self.genericWords.contains(shorter[0]) || shorter[0] == "atp" || shorter[0] == "wta")
        phrases = keepsShorter ? [tokens, shorter] : [tokens]
    }

    func appear(in tokens: [String]) -> Bool {
        phrases.contains { phrase in
            guard phrase.count <= tokens.count else { return false }
            return (0...(tokens.count - phrase.count)).contains { tokens[$0..<$0 + phrase.count].elementsEqual(phrase) }
        }
    }

    /// Whether `tokens` carry a replay word that isn't part of the tournament's own name ("ASB Classic").
    func isReplay(_ tokens: [String]) -> Bool {
        !Set(tokens).subtracting(phrases.first ?? []).isDisjoint(with: Self.replayWords)
    }

    /// One token per phrase to look up: the one `count` says is rarest.
    func lookupTokens(count: (String) -> Int) -> Set<String> {
        Set(phrases.compactMap { phrase in
            phrase.filter { !MatchText.isStopword($0) }.min { count($0) < count($1) }
        })
    }

    /// Text with "vs" is about one particular match; if that were this game, both players would have matched.
    static func namesMatchup(_ tokens: [String]) -> Bool {
        tokens.contains(where: matchupWords.contains)
    }
}
