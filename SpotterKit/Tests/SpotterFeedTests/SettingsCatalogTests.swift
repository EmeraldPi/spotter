import Foundation
import SpotterModels
import Testing
@testable import SpotterFeed

struct SettingsCatalogTests {
    @Test func hiddenLeagueWithNoGamesStillOfferedWithRawID() {
        let prefs = Preferences(hiddenLeagueIDs: ["old"])
        let items = SettingsCatalog.hiddenLeagues(games: [], preferences: prefs)
        #expect(items == [SettingsLeagueItem(id: "old", name: "old")])
        #expect(prefs == Preferences(hiddenLeagueIDs: ["old"]))
    }

    @Test func hiddenLeaguesUseKnownNamesAndLocalizedOrder() {
        let nba = makeLeague("nba", name: "NBA")
        let mlb = makeLeague("mlb", sport: .baseball, name: "MLB")
        let games = [makeGame(id: "1", league: nba), makeGame(id: "2", league: mlb)]
        let prefs = Preferences(hiddenLeagueIDs: [nba.id, mlb.id, "zzz"])
        let items = SettingsCatalog.hiddenLeagues(games: games, preferences: prefs)
        #expect(items.map(\.name) == ["MLB", "NBA", "zzz"])
        #expect(items.map(\.id) == [mlb.id, nba.id, "zzz"])
    }

    @Test func orderedLeaguesSavedFirstIncludingAbsentIDsHiddenRemain() {
        let nba = makeLeague("nba", name: "NBA")
        let prefs = Preferences(hiddenLeagueIDs: [nba.id], leagueOrder: ["gone", nba.id])
        let items = SettingsCatalog.orderedLeagues(games: [makeGame(id: "1", league: nba)], preferences: prefs)
        #expect(items.map(\.id) == ["gone", nba.id])
        #expect(items.map(\.name) == ["gone", "NBA"])
    }

    @Test func leagueOrderUsesBothDaysAndHomeFeedTies() {
        let a = makeLeague("a", name: "Alpha"), b = makeLeague("b", name: "Beta"), c = makeLeague("c", name: "Alpha")
        let tomorrow = now.addingTimeInterval(86_400)
        let games = [
            makeGame(id: "1", league: b), makeGame(id: "2", league: b, start: tomorrow),
            makeGame(id: "3", league: a), makeGame(id: "4", league: c),
        ]
        let items = SettingsCatalog.orderedLeagues(games: games, preferences: Preferences())
        // Beta has 2 games; Alpha ties break by name then id.
        #expect(items.map(\.id) == [b.id, a.id, c.id])
    }

    @Test func duplicateGamesDoNotInflateCounts() {
        let a = makeLeague("a", name: "Alpha"), b = makeLeague("b", name: "Beta")
        let games = [makeGame(id: "1", league: a), makeGame(id: "1", league: a), makeGame(id: "1", league: a),
                     makeGame(id: "2", league: b), makeGame(id: "3", league: b)]
        let items = SettingsCatalog.orderedLeagues(games: games, preferences: Preferences())
        #expect(items.map(\.id) == [b.id, a.id])
    }

    @Test func hiddenProjectionDedupesGamesFirstOccurrenceWins() {
        let first = makeLeague("nba", name: "First")
        let second = makeLeague("nba", name: "Second")
        let games = [makeGame(id: "1", league: first), makeGame(id: "1", league: second)]
        let items = SettingsCatalog.hiddenLeagues(games: games, preferences: Preferences(hiddenLeagueIDs: [first.id]))
        #expect(items == [SettingsLeagueItem(id: first.id, name: "First")])
    }

    @Test func absentLeagueNameFallsBackToRawID() {
        let prefs = Preferences(leagueOrder: ["basketball/retired"])
        let items = SettingsCatalog.orderedLeagues(games: [], preferences: prefs)
        #expect(items == [SettingsLeagueItem(id: "basketball/retired", name: "basketball/retired")])
    }

    @Test func projectionDoesNotMutatePreferences() {
        let nba = makeLeague("nba")
        let prefs = Preferences(hiddenLeagueIDs: ["old"], leagueOrder: ["old", "x", "old"])
        let copy = prefs
        _ = SettingsCatalog.orderedLeagues(games: [makeGame(id: "1", league: nba)], preferences: prefs)
        _ = SettingsCatalog.hiddenLeagues(games: [], preferences: prefs)
        #expect(prefs == copy)
    }
}
