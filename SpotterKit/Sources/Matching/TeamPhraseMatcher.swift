public enum TeamPhraseMatcher {
    public enum Strength: Sendable { case named, abbreviationOnly }

    private struct Span {
        let range: Range<Int>
        let fromAbbreviation: Bool
    }

    /// Both teams found as non-overlapping contiguous token runs; nil if either is missing.
    public static func match(_ tokens: [String], away: TeamPhrases, home: TeamPhrases) -> Strength? {
        let awaySpans = spans(in: tokens, for: away)
        let homeSpans = spans(in: tokens, for: home)
        var found: Strength?
        for a in awaySpans {
            for h in homeSpans where !a.range.overlaps(h.range) {
                if !a.fromAbbreviation && !h.fromAbbreviation { return .named }
                found = .abbreviationOnly
            }
        }
        return found
    }

    private static func spans(in tokens: [String], for team: TeamPhrases) -> [Span] {
        var result: [Span] = []
        for phrase in team.phrases where phrase.count <= tokens.count {
            for start in 0...(tokens.count - phrase.count) where Array(tokens[start..<start + phrase.count]) == phrase {
                result.append(Span(range: start..<start + phrase.count, fromAbbreviation: false))
            }
        }
        if let abbreviation = team.abbreviation {
            for (index, token) in tokens.enumerated() where token == abbreviation {
                result.append(Span(range: index..<index + 1, fromAbbreviation: true))
            }
        }
        return result
    }
}
