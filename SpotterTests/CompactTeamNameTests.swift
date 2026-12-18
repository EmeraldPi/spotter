import Foundation
import SpotterModels
import Testing
@testable import Spotter

// Team-name candidates for the compact card slot: the full name is preferred, and
// shorter names follow so `ViewThatFits` can avoid a truncated long name.
@Suite struct CompactTeamNameTests {
    @Test func fullNameComesFirstThenShortNameThenAbbreviation() {
        #expect(
            CompactTeamName.candidates(displayName: "Portland Trail Blazers", shortName: "Trail Blazers", abbreviation: "POR")
                == ["Portland Trail Blazers", "Trail Blazers", "POR"])
    }

    @Test func duplicatesAreDropped() {
        #expect(CompactTeamName.candidates(displayName: "Trail Blazers", shortName: "Trail Blazers", abbreviation: "POR") == ["Trail Blazers", "POR"])
        #expect(CompactTeamName.candidates(displayName: "TBD", shortName: "tbd", abbreviation: "TBD") == ["TBD", "tbd"])
    }

    @Test func emptyEntriesAreSkipped() {
        #expect(CompactTeamName.candidates(displayName: "", shortName: "Trail Blazers", abbreviation: "POR") == ["Trail Blazers", "POR"])
        #expect(CompactTeamName.candidates(displayName: "  ", shortName: "", abbreviation: "POR") == ["POR"])
    }

    @Test func allEmptyKeepsOneEmptyCandidate() {
        #expect(CompactTeamName.candidates(displayName: "", shortName: " ", abbreviation: "") == [""])
    }

    @Test func surroundingWhitespaceIsTrimmed() {
        #expect(CompactTeamName.candidates(displayName: "  Boston Bruins  ", shortName: "Bruins", abbreviation: "BOS") == ["Boston Bruins", "Bruins", "BOS"])
    }

    @Test func tennisDoublesPairIsKeptOnce() {
        let pair = "A. Verylongsurname / B. Anotherlongsurname"
        #expect(CompactTeamName.candidates(displayName: pair, shortName: pair, abbreviation: pair) == [pair])
    }

    @Test func competitorConvenienceUsesItsNameFields() {
        let competitor = Competitor(
            key: TeamKey(leagueID: "basketball/nba", teamID: "22"),
            displayName: "Portland Trail Blazers", shortName: "Trail Blazers", abbreviation: "POR",
            location: "Portland", colorHex: nil, alternateColorHex: nil,
            logoURL: nil, logoDarkURL: nil, score: nil, isHome: false)
        #expect(CompactTeamName.candidates(for: competitor) == ["Portland Trail Blazers", "Trail Blazers", "POR"])
    }
}
