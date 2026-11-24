import Testing
@testable import SpotterTV

@Suite struct TVLeagueRowTests {
    @Test func singularGameCountUsesTheSingularWord() {
        #expect(TVLeagueRow.accessibilityLabel(leagueName: "NBA", gameCount: 1) == "NBA, 1 game")
    }

    @Test func pluralGameCountUsesThePluralWord() {
        #expect(TVLeagueRow.accessibilityLabel(leagueName: "NBA", gameCount: 3) == "NBA, 3 games")
    }
}
