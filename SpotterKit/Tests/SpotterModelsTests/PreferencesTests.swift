import Foundation
import Testing
@testable import SpotterModels

private let lakers = FavoriteTeam(key: TeamKey(leagueID: "basketball/nba", teamID: "13"), displayName: "Los Angeles Lakers", abbreviation: "LAL")

@Test func toggleFavoriteAddsThenRemoves() {
    var prefs = Preferences()
    prefs.toggleFavorite(lakers)
    #expect(prefs.isFavorite(lakers.key))
    prefs.toggleFavorite(lakers)
    #expect(!prefs.isFavorite(lakers.key))
    #expect(prefs.favoriteTeams.isEmpty)
}

@Test func setHiddenInsertsAndRemoves() {
    var prefs = Preferences()
    prefs.setHidden(true, leagueID: "basketball/nba")
    #expect(prefs.hiddenLeagueIDs == ["basketball/nba"])
    prefs.setHidden(false, leagueID: "basketball/nba")
    #expect(prefs.hiddenLeagueIDs.isEmpty)
}

@Test func preferencesRoundTripCodable() throws {
    var prefs = Preferences()
    prefs.toggleFavorite(lakers)
    prefs.setHidden(true, leagueID: "hockey/nhl")
    prefs.leagueOrder = ["basketball/nba", "hockey/nhl"]
    let data = try JSONEncoder().encode(prefs)
    #expect(try JSONDecoder().decode(Preferences.self, from: data) == prefs)
}
