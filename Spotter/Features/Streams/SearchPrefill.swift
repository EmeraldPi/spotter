import SpotterModels

/// Builds the Search query for the "Search Channels" button on a game with no matched streams.
enum SearchPrefill {
    static func query(for game: Game) -> String {
        let away = pick(game.away)
        let home = pick(game.home)
        let teams: String
        switch (away.isEmpty, home.isEmpty) {
        case (true, true): teams = ""
        case (false, true): teams = away
        case (true, false): teams = home
        case (false, false):
            teams = away.caseInsensitiveCompare(home) == .orderedSame ? away : "\(away) \(home)"
        }
        return teams.isEmpty ? trimmed(game.matchupTitle) : teams
    }

    private static func pick(_ competitor: Competitor) -> String {
        for value in [competitor.shortName, competitor.displayName, competitor.abbreviation] {
            let text = trimmed(value)
            if !text.isEmpty { return text }
        }
        return ""
    }

    private static func trimmed(_ value: String) -> String {
        value.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
