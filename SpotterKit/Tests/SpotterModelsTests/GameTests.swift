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

@Test func isLiveReflectsState() {
    #expect(!makeGame().isLive)
    // The fixture starts at the epoch, so evaluate inside its window with an explicit instant.
    #expect(!makeGame().isLive(at: Date(timeIntervalSince1970: 60)))
    #expect(makeGame(state: .live).isLive(at: Date(timeIntervalSince1970: 60)))
}
