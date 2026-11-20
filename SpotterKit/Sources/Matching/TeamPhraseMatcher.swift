public enum TeamPhraseMatcher {
    public enum Strength: Sendable { case named, abbreviationOnly }

    /// Both teams found as non-overlapping contiguous token runs; nil if either is missing.
    ///
    /// Complexity: O(T × P) to find spans (T text tokens, P phrases per team; a phrase is compared in place only at
    /// positions whose token equals its first token, with no allocation per window), then O(A + H) to decide whether
    /// a disjoint away/home pair exists: an away span fits iff some home span ends at or before it starts, or starts
    /// at or after it ends, which only needs the home span that ends earliest and the one that starts latest.
    public static func match(_ tokens: [String], away: TeamPhrases, home: TeamPhrases) -> Strength? {
        let awayNamed = namedSpans(in: tokens, for: away)
        let homeNamed = namedSpans(in: tokens, for: home)
        if hasDisjointPair(awayNamed, homeNamed) { return .named }
        let awayAll = awayNamed + abbreviationSpans(in: tokens, for: away)
        let homeAll = homeNamed + abbreviationSpans(in: tokens, for: home)
        return hasDisjointPair(awayAll, homeAll) ? .abbreviationOnly : nil
    }

    private static func hasDisjointPair(_ away: [Range<Int>], _ home: [Range<Int>]) -> Bool {
        guard let earliestEnd = home.map(\.upperBound).min(), let latestStart = home.map(\.lowerBound).max() else {
            return false
        }
        return away.contains { earliestEnd <= $0.lowerBound || latestStart >= $0.upperBound }
    }

    private static func namedSpans(in tokens: [String], for team: TeamPhrases) -> [Range<Int>] {
        var result: [Range<Int>] = []
        for phrase in team.phrases {
            let length = phrase.count
            guard length > 0, length <= tokens.count else { continue }
            let first = phrase[0]
            for start in 0...(tokens.count - length) where tokens[start] == first {
                var offset = 1
                while offset < length, tokens[start + offset] == phrase[offset] { offset += 1 }
                if offset == length { result.append(start..<start + length) }
            }
        }
        return result
    }

    private static func abbreviationSpans(in tokens: [String], for team: TeamPhrases) -> [Range<Int>] {
        guard let abbreviation = team.abbreviation else { return [] }
        return tokens.indices.filter { tokens[$0] == abbreviation }.map { $0..<$0 + 1 }
    }
}
