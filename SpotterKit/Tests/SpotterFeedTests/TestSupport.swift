import Foundation
import SpotterModels

let nyCalendar: Calendar = {
    var c = Calendar(identifier: .gregorian)
    c.timeZone = TimeZone(identifier: "America/New_York")!
    return c
}()

func local(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 0, _ min: Int = 0) -> Date {
    nyCalendar.date(from: DateComponents(year: y, month: m, day: d, hour: h, minute: min))!
}

let now = local(2026, 11, 17, 20, 0)

func makeLeague(_ slug: String, sport: Sport = .basketball, name: String? = nil) -> League {
    League(id: "\(sport.rawValue)/\(slug)", sport: sport, slug: slug, name: name ?? slug.uppercased(), abbreviation: slug.uppercased())
}

func makeCompetitor(_ league: League, _ team: String, home: Bool) -> Competitor {
    Competitor(
        key: TeamKey(leagueID: league.id, teamID: team), displayName: team, shortName: team, abbreviation: team,
        location: nil, colorHex: nil, alternateColorHex: nil, logoURL: nil, logoDarkURL: nil, score: nil, isHome: home)
}

func makeGame(
    id: String, league: League = makeLeague("nba"), start: Date = now, state: GameState = .scheduled,
    home: String = "h", away: String = "a"
) -> Game {
    Game(
        id: id, league: league, startDate: start, name: "\(away) at \(home)", shortName: "\(away)@\(home)",
        status: GameStatus(state: state, shortDetail: "", detail: ""),
        away: makeCompetitor(league, away, home: false), home: makeCompetitor(league, home, home: true),
        broadcasts: [])
}

func favorite(_ league: League, _ team: String) -> FavoriteTeam {
    FavoriteTeam(key: TeamKey(leagueID: league.id, teamID: team), displayName: team, abbreviation: team)
}
