import Foundation
import Testing
@testable import SpotterModels

struct PreferencesEditingTests {
    private func fav(_ league: String, _ team: String) -> FavoriteTeam {
        FavoriteTeam(key: TeamKey(leagueID: league, teamID: team), displayName: team, abbreviation: team)
    }

    @Test func reorderFavoritesKnownUniqueFirstThenOmitted() {
        let a = fav("nba", "A"), b = fav("nba", "B"), c = fav("nba", "C")
        var prefs = Preferences(favoriteTeams: [a, b, c])
        prefs.reorderFavorites([c.key, a.key, c.key, TeamKey(leagueID: "nba", teamID: "unknown")])
        #expect(prefs.favoriteTeams == [c, a, b])
    }

    @Test func reorderPreservesPreExistingDuplicateEntries() throws {
        let json = """
        {"favoriteTeams":[
         {"key":{"leagueID":"nba","teamID":"A"},"displayName":"A1","abbreviation":"A"},
         {"key":{"leagueID":"nba","teamID":"B"},"displayName":"B","abbreviation":"B"},
         {"key":{"leagueID":"nba","teamID":"A"},"displayName":"A2","abbreviation":"A"}]}
        """
        var prefs = try JSONDecoder().decode(Preferences.self, from: Data(json.utf8))
        #expect(prefs.favoriteTeams.count == 3)
        prefs.reorderFavorites([TeamKey(leagueID: "nba", teamID: "A")])
        #expect(prefs.favoriteTeams.map(\.displayName) == ["A1", "A2", "B"])
        prefs.reorderFavorites([TeamKey(leagueID: "nba", teamID: "B"), TeamKey(leagueID: "nba", teamID: "zz")])
        #expect(prefs.favoriteTeams.map(\.displayName) == ["B", "A1", "A2"])
    }

    @Test func removeFavoriteRemovesOnlyThatKeyAndRepeatIsNoOp() {
        let a = fav("nba", "A"), b = fav("nba", "B"), c = fav("nba", "C")
        var prefs = Preferences(favoriteTeams: [a, b, c])
        prefs.removeFavorite(b.key)
        #expect(prefs.favoriteTeams == [a, c])
        let after = prefs
        prefs.removeFavorite(b.key)
        #expect(prefs == after)
    }

    @Test func sameTeamIDInDifferentLeaguesIsIndependent() {
        let nba = fav("nba", "1"), nfl = fav("nfl", "1")
        var prefs = Preferences(favoriteTeams: [nba, nfl])
        prefs.removeFavorite(nba.key)
        #expect(prefs.favoriteTeams == [nfl])
        prefs = Preferences(favoriteTeams: [nba, nfl])
        prefs.reorderFavorites([nfl.key])
        #expect(prefs.favoriteTeams == [nfl, nba])
    }

    @Test func leagueOrderDeduplicatesAndAppendsOmittedInPreviousOrder() {
        var prefs = Preferences(leagueOrder: ["old", "nba"])
        prefs.setLeagueOrder(["nba", "nba", "new"])
        #expect(prefs.leagueOrder == ["nba", "new", "old"])
    }

    @Test func leagueOrderPreservesAbsentIDs() {
        var prefs = Preferences(hiddenLeagueIDs: ["x"], leagueOrder: ["a", "gone", "b"])
        prefs.setLeagueOrder(["b"])
        #expect(prefs.leagueOrder == ["b", "a", "gone"])
        #expect(prefs.hiddenLeagueIDs == ["x"])
    }

    @Test func invalidChannelHoursDefaultPreservingGuide() {
        let value = SourceRefreshIntervals(channelsHours: 0, guideHours: 6)
        #expect(value.channelsHours == 24)
        #expect(value.guideHours == 6)
    }
}
