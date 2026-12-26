import Foundation
import Testing
@testable import SpotterModels

private func makeBroadcast(_ name: String, national: Bool, priority: Int) -> Broadcast {
    Broadcast(name: name, shortName: name, callLetters: nil, slug: nil, medium: .tv, isNational: national, priority: priority)
}

private func makeCompetitor(_ id: String, home: Bool) -> Competitor {
    Competitor(
        key: TeamKey(leagueID: "basketball/nba", teamID: id), displayName: "Team \(id)", shortName: id,
        abbreviation: id, location: nil, colorHex: nil, alternateColorHex: nil, logoURL: nil,
        logoDarkURL: nil, score: nil, isHome: home)
}

private func makeGame(state: GameState = .scheduled, broadcasts: [Broadcast] = []) -> Game {
    Game(
        id: "1",
        league: League(id: "basketball/nba", sport: .basketball, slug: "nba", name: "NBA", abbreviation: "NBA"),
        startDate: Date(timeIntervalSince1970: 0), name: "A at B", shortName: "A @ B",
        status: GameStatus(state: state, shortDetail: "7:00 PM", detail: "7:00 PM ET"),
        away: makeCompetitor("A", home: false), home: makeCompetitor("B", home: true), broadcasts: broadcasts)
}

@Test func nationalAndLocalSplitByIsNationalSortedByPriority() {
    let game = makeGame(broadcasts: [
        makeBroadcast("KJZZ", national: false, priority: 2),
        makeBroadcast("NBC", national: true, priority: 3),
        makeBroadcast("Spectrum", national: false, priority: 1),
    ])
    #expect(game.nationalBroadcasts.map(\.name) == ["NBC"])
    #expect(game.localBroadcasts.map(\.name) == ["Spectrum", "KJZZ"])
}

@Test func involvesMatchesEitherCompetitor() {
    let game = makeGame()
    #expect(game.involves(game.home.key))
    #expect(game.involves(game.away.key))
    #expect(!game.involves(TeamKey(leagueID: "basketball/nba", teamID: "Z")))
}

private func matchupCompetitor(
    _ id: String, name: String, abbr: String, home: Bool
) -> Competitor {
    Competitor(
        key: TeamKey(leagueID: "soccer/eng.championship", teamID: id), displayName: name,
        shortName: name, abbreviation: abbr, location: nil, colorHex: nil, alternateColorHex: nil,
        logoURL: nil, logoDarkURL: nil, score: nil, isHome: home)
}

private func matchupGame(
    name: String, shortName: String, awayName: String, homeName: String,
    awayAbbr: String, homeAbbr: String
) -> Game {
    Game(
        id: "g",
        league: League(
            id: "soccer/eng.championship", sport: .soccer, slug: "eng.championship",
            name: "English League Championship", abbreviation: "English League Championship"),
        startDate: Date(timeIntervalSince1970: 0), name: name, shortName: shortName,
        status: GameStatus(state: .final, shortDetail: "FT", detail: "FT"),
        away: matchupCompetitor("a", name: awayName, abbr: awayAbbr, home: false),
        home: matchupCompetitor("h", name: homeName, abbr: homeAbbr, home: true),
        broadcasts: [])
}

@Test func matchupTitleSynthesizesWhenESPNNameIsSeasonName() {
    // Header soccer discovery reports the season name as the event name/shortName for every match.
    let game = matchupGame(
        name: "2026-27 English League Championship",
        shortName: "2026-27 English League Championship",
        awayName: "Norwich City", homeName: "West Ham United", awayAbbr: "NOR", homeAbbr: "WHU")
    #expect(game.matchupTitle == "Norwich City at West Ham United")
    #expect(game.matchupShortTitle == "NOR @ WHU")
}

@Test func matchupTitleKeepsIdentifyingESPNNames() {
    let game = matchupGame(
        name: "Norwich City at West Ham United", shortName: "NOR @ WHU",
        awayName: "Norwich City", homeName: "West Ham United", awayAbbr: "NOR", homeAbbr: "WHU")
    #expect(game.matchupTitle == "Norwich City at West Ham United")
    #expect(game.matchupShortTitle == "NOR @ WHU")
}

@Test func matchupTitleKeepsHeadlineNamingBothCompetitors() {
    let game = matchupGame(
        name: "UFC Fight Night: Procházka vs. Stirling", shortName: "UFC Fight Night",
        awayName: "Navajo Stirling", homeName: "Jiří Procházka", awayAbbr: "N. Stirling",
        homeAbbr: "J. Procházka")
    #expect(game.matchupTitle == "UFC Fight Night: Procházka vs. Stirling")
}

@Test func matchupTitleSynthesizesWhenESPNNameIsTournamentName() {
    let game = matchupGame(
        name: "Nitto ATP Finals", shortName: "Nitto ATP Finals",
        awayName: "Carlos Alcaraz", homeName: "Daniil Medvedev", awayAbbr: "C. Alcaraz",
        homeAbbr: "D. Medvedev")
    #expect(game.matchupTitle == "Carlos Alcaraz at Daniil Medvedev")
    #expect(game.matchupShortTitle == "C. Alcaraz @ D. Medvedev")
}

@Test func matchupTitleFallsBackToRawNameWhenCompetitorsUnnamed() {
    let game = matchupGame(
        name: "Some Tournament", shortName: "SOME",
        awayName: "", homeName: "", awayAbbr: "", homeAbbr: "")
    #expect(game.matchupTitle == "Some Tournament")
    #expect(game.matchupShortTitle == "SOME")
}

@Test func isLiveReflectsState() {
    #expect(!makeGame().isLive)
    // The fixture starts at the epoch, so evaluate inside its window with an explicit instant.
    #expect(!makeGame().isLive(at: Date(timeIntervalSince1970: 60)))
    #expect(makeGame(state: .live).isLive(at: Date(timeIntervalSince1970: 60)))
}
