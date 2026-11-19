#if DEBUG
import Foundation
import ESPNClient
import SpotterModels

/// Games decoded from bundled ESPN fixtures, re-dated around "now" so previews always show today's/tomorrow's slate.
enum PreviewData {
    static let games: [Game] = {
        let nba = decode("header-nba")
        let soccer = decode("header-soccer-discovery")
        let base = Calendar.current.startOfDay(for: .now)
        var result: [Game] = []
        for (index, game) in (nba.prefix(6) + soccer.prefix(5)).enumerated() {
            // Spread across today (+3h … ) and tomorrow.
            let offset: TimeInterval = index < 8 ? Double(index) * 2400 + 3600 * 14 : 86400 + 3600 * 15 + Double(index) * 1800
            result.append(game.rescheduled(to: base.addingTimeInterval(offset)))
        }
        if result.count > 1 {
            result[0] = result[0].rescheduled(to: .now.addingTimeInterval(-3600), live: (88, 82, "Q3 4:12", "4:12 - 3rd Quarter"))
            result[6 % result.count] = result[6 % result.count].rescheduled(to: .now.addingTimeInterval(-3000), live: (1, 1, "62'", "62' - 2nd Half"))
        }
        return result
    }()

    static var liveGame: Game { games[0] }
    static var scheduledGame: Game { games.first { $0.status.state == .scheduled } ?? games[1] }

    static let preferences = Preferences(
        favoriteTeams: [games[1].home.favoriteTeam])

    @MainActor static func scheduleStore() -> ScheduleStore { ScheduleStore(previewGames: games) }
    @MainActor static func preferencesStore(_ prefs: Preferences = Preferences()) -> PreferencesStore {
        PreferencesStore(previewPreferences: prefs)
    }

    private static func decode(_ name: String) -> [Game] {
        guard let url = Bundle.main.url(forResource: name, withExtension: "json"),
            let data = try? Data(contentsOf: url),
            let games = try? ESPNHeaderDecoder.decode(data)
        else { return [] }
        return games
    }
}

private extension Game {
    func rescheduled(to date: Date, live: (Int, Int, String, String)? = nil) -> Game {
        let status = live.map { GameStatus(state: .live, shortDetail: $0.2, detail: $0.3) }
            ?? GameStatus(state: .scheduled, shortDetail: "", detail: "")
        func scored(_ c: Competitor, _ score: Int?) -> Competitor {
            Competitor(
                key: c.key, displayName: c.displayName, shortName: c.shortName, abbreviation: c.abbreviation,
                location: c.location, colorHex: c.colorHex, alternateColorHex: c.alternateColorHex,
                logoURL: c.logoURL, logoDarkURL: c.logoDarkURL, score: score.map(String.init), isHome: c.isHome)
        }
        return Game(
            id: id, league: league, startDate: date, name: name, shortName: shortName, status: status,
            away: scored(away, live?.0), home: scored(home, live?.1), broadcasts: broadcasts)
    }
}
#endif
