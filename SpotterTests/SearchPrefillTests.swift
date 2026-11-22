import Foundation
import SpotterModels
import Testing
@testable import Spotter

private let league = League(id: "basketball/nba", sport: .basketball, slug: "nba", name: "NBA", abbreviation: "NBA")

private func side(_ short: String, display: String? = nil, abbreviation: String? = nil) -> Competitor {
    Competitor(
        key: TeamKey(leagueID: league.id, teamID: short), displayName: display ?? short, shortName: short,
        abbreviation: abbreviation ?? short, location: nil, colorHex: nil, alternateColorHex: nil,
        logoURL: nil, logoDarkURL: nil, score: nil, isHome: false)
}

private func game(away: Competitor, home: Competitor, name: String = "") -> Game {
    Game(
        id: "g", league: league, startDate: Date(timeIntervalSince1970: 1_795_262_400), name: name, shortName: "",
        status: GameStatus(state: .scheduled, shortDetail: "", detail: ""), away: away, home: home, broadcasts: [])
}

struct SearchPrefillTests {
    @Test func usesBothShortNames() {
        #expect(SearchPrefill.query(for: game(away: side("Grizzlies"), home: side("Cavaliers"))) == "Grizzlies Cavaliers")
    }

    @Test func blankShortNameFallsBackToDisplayNameThenAbbreviation() {
        let away = side("  ", display: "Memphis Grizzlies", abbreviation: "MEM")
        #expect(SearchPrefill.query(for: game(away: away, home: side("Cavaliers"))) == "Memphis Grizzlies Cavaliers")
        let bare = side("", display: "", abbreviation: "MEM")
        #expect(SearchPrefill.query(for: game(away: bare, home: side("Cavaliers"))) == "MEM Cavaliers")
    }

    @Test func identicalNamesAppearOnce() {
        #expect(SearchPrefill.query(for: game(away: side("TBD"), home: side("tbd"))) == "TBD")
    }

    @Test func allBlankFallsBackToGameNameThenEmpty() {
        let blank = side("", display: "", abbreviation: "")
        #expect(
            SearchPrefill.query(for: game(away: blank, home: blank, name: " UFC 300: Main Card ")) == "UFC 300: Main Card")
        #expect(SearchPrefill.query(for: game(away: blank, home: blank, name: "  ")) == "")
    }

    @Test func trimsWhitespaceAndNewlines() {
        #expect(SearchPrefill.query(for: game(away: side(" Lakers\n"), home: side("\tCeltics "))) == "Lakers Celtics")
    }
}
