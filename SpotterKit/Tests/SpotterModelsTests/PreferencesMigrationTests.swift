import Foundation
import Testing
@testable import SpotterModels

// Literal pre-Phase-5 JSON; deliberately not produced by the new encoder.
private let legacyJSON = """
{
  "favoriteTeams": [
    {"key": {"leagueID": "basketball/nba", "teamID": "13"}, "displayName": "Los Angeles Lakers", "abbreviation": "LAL"},
    {"key": {"leagueID": "hockey/nhl", "teamID": "7"}, "displayName": "Boston Bruins", "abbreviation": "BOS"}
  ],
  "hiddenLeagueIDs": ["soccer/eng.1", "mma/ufc"],
  "leagueOrder": ["hockey/nhl", "basketball/nba", "baseball/mlb", "football/nfl"]
}
"""

private let legacyFavorites = [
    FavoriteTeam(key: TeamKey(leagueID: "basketball/nba", teamID: "13"), displayName: "Los Angeles Lakers", abbreviation: "LAL"),
    FavoriteTeam(key: TeamKey(leagueID: "hockey/nhl", teamID: "7"), displayName: "Boston Bruins", abbreviation: "BOS"),
]
private let legacyOrder = ["hockey/nhl", "basketball/nba", "baseball/mlb", "football/nfl"]

private func decode(_ json: String) throws -> Preferences {
    try JSONDecoder().decode(Preferences.self, from: Data(json.utf8))
}

@Test func legacyJSONPreservesAllCollections() throws {
    let prefs = try decode(legacyJSON)
    #expect(prefs.favoriteTeams == legacyFavorites)
    #expect(prefs.hiddenLeagueIDs == ["soccer/eng.1", "mma/ufc"])
    #expect(prefs.leagueOrder == legacyOrder)
    #expect(prefs.appearance == .system)
    #expect(prefs.refreshIntervals.channelsHours == 24)
    #expect(prefs.refreshIntervals.guideHours == 4)
}

@Test func emptyObjectDefaults() throws {
    let prefs = try decode("{}")
    #expect(prefs == Preferences())
    #expect(prefs.favoriteTeams.isEmpty)
    #expect(prefs.hiddenLeagueIDs.isEmpty)
    #expect(prefs.leagueOrder.isEmpty)
    #expect(prefs.appearance == .system)
    #expect(prefs.refreshIntervals == SourceRefreshIntervals())
}

@Test func missingLegacyCollectionsDefaultIndependently() throws {
    let prefs = try decode(#"{"leagueOrder": ["hockey/nhl"]}"#)
    #expect(prefs.leagueOrder == ["hockey/nhl"])
    #expect(prefs.favoriteTeams.isEmpty)
    #expect(prefs.hiddenLeagueIDs.isEmpty)
}

@Test func unknownAppearanceKeepsCollections() throws {
    let json = legacyJSON.replacingOccurrences(of: "{\n", with: "{\n  \"appearance\": \"sepia\",\n  \"refreshIntervals\": {\"channelsHours\": 12, \"guideHours\": 6},\n")
    let prefs = try decode(json)
    #expect(prefs.appearance == .system)
    #expect(prefs.refreshIntervals == SourceRefreshIntervals(channelsHours: 12, guideHours: 6))
    #expect(prefs.favoriteTeams == legacyFavorites)
    #expect(prefs.hiddenLeagueIDs == ["soccer/eng.1", "mma/ufc"])
    #expect(prefs.leagueOrder == legacyOrder)
}

@Test(arguments: [
    #"{"appearance": null, "refreshIntervals": null}"#,
    #"{"appearance": 5, "refreshIntervals": "daily"}"#,
    #"{"appearance": "neon", "refreshIntervals": [1, 2]}"#,
    #"{"appearance": ["dark"], "refreshIntervals": {"channelsHours": "x", "guideHours": null}}"#,
    #"{"refreshIntervals": {"channelsHours": 0, "guideHours": 0}}"#,
    #"{"refreshIntervals": {"channelsHours": -1, "guideHours": 25}}"#,
    #"{"refreshIntervals": {"channelsHours": 169}}"#,
    #"{"refreshIntervals": {}}"#,
])
func invalidNewFieldsDefaultIndependently(newFields: String) throws {
    let json = legacyJSON.replacingOccurrences(of: "{\n", with: "{\n" + newFields.dropFirst().dropLast() + ",\n")
    let prefs = try decode(json)
    #expect(prefs.appearance == .system)
    #expect(prefs.refreshIntervals == SourceRefreshIntervals())
    #expect(prefs.favoriteTeams == legacyFavorites)
    #expect(prefs.hiddenLeagueIDs == ["soccer/eng.1", "mma/ufc"])
    #expect(prefs.leagueOrder == legacyOrder)
}

@Test func partialNestedIntervalsKeepValidSibling() throws {
    let prefs = try decode(#"{"appearance": "dark", "refreshIntervals": {"channelsHours": 12, "guideHours": 99}}"#)
    #expect(prefs.appearance == .dark)
    #expect(prefs.refreshIntervals == SourceRefreshIntervals(channelsHours: 12, guideHours: 4))
}

@Test(arguments: AppearancePreference.allCases)
func allAppearancesAndBoundaryIntervalsRoundTrip(appearance: AppearancePreference) throws {
    for intervals in [SourceRefreshIntervals(channelsHours: 1, guideHours: 1), SourceRefreshIntervals(channelsHours: 168, guideHours: 24)] {
        let prefs = Preferences(
            favoriteTeams: legacyFavorites,
            hiddenLeagueIDs: ["soccer/eng.1"],
            leagueOrder: legacyOrder,
            appearance: appearance,
            refreshIntervals: intervals
        )
        let data = try JSONEncoder().encode(prefs)
        let decoded = try JSONDecoder().decode(Preferences.self, from: data)
        #expect(decoded == prefs)
        #expect(decoded.favoriteTeams == legacyFavorites)
        #expect(decoded.leagueOrder == legacyOrder)
    }
}

@Test func encodingWritesNewFields() throws {
    let data = try JSONEncoder().encode(Preferences(appearance: .light))
    let object = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
    #expect(object["appearance"] as? String == "light")
    #expect(object["refreshIntervals"] != nil)
    #expect(object["favoriteTeams"] != nil)
}
