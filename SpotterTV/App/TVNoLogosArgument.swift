import Foundation
import SpotterModels

/// DEBUG-only: `-SpotterNoLogos` (demo content only) seeds the demo schedule with the SAME games, teams, dates and scores
/// but without either ESPN logo URL, so a UI test makes no ESPN logo request (a logo cache hit would not be isolation).
/// Demo channels carry no logo URL. Release builds never enable it.
enum TVNoLogosArgument {
    static let flag = "-SpotterNoLogos"

    static func isEnabled(in arguments: [String]) -> Bool {
        #if DEBUG
        arguments.contains(flag)
        #else
        false
        #endif
    }

    static var isEnabled: Bool { isEnabled(in: ProcessInfo.processInfo.arguments) }

    static func withoutLogos(_ game: Game) -> Game {
        func bare(_ c: Competitor) -> Competitor {
            Competitor(
                key: c.key, displayName: c.displayName, shortName: c.shortName, abbreviation: c.abbreviation,
                location: c.location, colorHex: c.colorHex, alternateColorHex: c.alternateColorHex,
                logoURL: nil, logoDarkURL: nil, score: c.score, isHome: c.isHome)
        }
        return Game(
            id: game.id, league: game.league, startDate: game.startDate, name: game.name, shortName: game.shortName,
            status: game.status, away: bare(game.away), home: bare(game.home), broadcasts: game.broadcasts)
    }
}
