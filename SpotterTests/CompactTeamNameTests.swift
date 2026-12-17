import Foundation
import SpotterModels
import Testing
@testable import Spotter

// Ticket 01 (show-full-team-names): the compact card label ladder.
// Names are fixture-real unless a length boundary needs a synthetic string;
// those self-check their counts first so a miscount fails loudly.
@Suite struct CompactTeamNameTests {
    @Test func namesThatFitOrTruncateReadablyShowTheFullName() {
        for display in ["Boston Bruins", "Carlos Alcaraz", "Daniil Medvedev", "Portland Trail Blazers",
                        "Montana State Bobcats", "Illinois State Redbirds", "Louisiana Christian Wildcats",
                        "C. Harrison / N. Skupski"] {
            #expect(display.count <= 34)
            #expect(CompactTeamName.label(displayName: display, shortName: display, abbreviation: "XXX") == display)
        }
    }

    @Test func boundaryAtThirtyFourCharacters() {
        let atLimit = String(repeating: "a", count: 34)
        #expect(CompactTeamName.label(displayName: atLimit, shortName: "Short", abbreviation: "AB") == atLimit)

        let pastLimit = String(repeating: "a", count: 35)
        #expect(CompactTeamName.label(displayName: pastLimit, shortName: "Short", abbreviation: "AB") == "Short")
    }

    @Test func veryLongNameFallsBackToUsableShortName() {
        let display = "University of Louisiana Christian Wildcats"
        #expect(display.count > 34)
        #expect(CompactTeamName.label(displayName: display, shortName: "LA Christian", abbreviation: "LCHR") == "LA Christian")
    }

    @Test func veryLongNameWithUnusableShortNameFallsBackToAbbreviation() {
        let display = "Christopher Alexander Thompson Junior"
        #expect(display.count > 34)
        #expect(CompactTeamName.label(displayName: display, shortName: display, abbreviation: "CAT") == "CAT")

        // A shortName over the 18-character budget is not usable either.
        let longShortName = String(repeating: "b", count: 19)
        let pastLimit = String(repeating: "a", count: 35)
        #expect(CompactTeamName.label(displayName: pastLimit, shortName: longShortName, abbreviation: "AB") == "AB")
    }

    @Test func veryLongNameWithNoUsableFallbackKeepsTheFullName() {
        // Tennis doubles shape: shortName and abbreviation are the displayName itself,
        // so neither is shorter than truncating the full name.
        let display = "A. Verylongsurname / B. Anotherlongsurname"
        #expect(display.count > 34)
        #expect(CompactTeamName.label(displayName: display, shortName: display, abbreviation: display) == display)
    }

    @Test func emptyDisplayNameFallsBackThroughShortNameToAbbreviation() {
        #expect(CompactTeamName.label(displayName: "", shortName: "Trail Blazers", abbreviation: "POR") == "Trail Blazers")
        #expect(CompactTeamName.label(displayName: "  ", shortName: "", abbreviation: "POR") == "POR")
        #expect(CompactTeamName.label(displayName: "", shortName: "", abbreviation: "") == "")
    }

    @Test func surroundingWhitespaceIsTrimmed() {
        #expect(CompactTeamName.label(displayName: "  Boston Bruins  ", shortName: "Bruins", abbreviation: "BOS") == "Boston Bruins")
    }

    @Test func competitorConvenienceUsesItsNameFields() {
        let competitor = Competitor(
            key: TeamKey(leagueID: "basketball/nba", teamID: "22"),
            displayName: "Portland Trail Blazers", shortName: "Trail Blazers", abbreviation: "POR",
            location: "Portland", colorHex: nil, alternateColorHex: nil,
            logoURL: nil, logoDarkURL: nil, score: nil, isHome: false)
        #expect(CompactTeamName.label(for: competitor) == "Portland Trail Blazers")
    }
}
