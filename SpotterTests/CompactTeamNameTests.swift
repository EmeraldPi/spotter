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

    // Ticket 02: the league page's wide cards keep long display names that the
    // compact Games cards fall back on. Wide budgets: 36 visible characters,
    // readable-truncation max 72 (default Dynamic Type, iPhone list width).
    @Test func wideKeepsLongDisplayNamesThatCompactFallsBackOn() {
        let display = "University of Louisiana Christian Wildcats"
        #expect(display.count > 34 && display.count <= 72)
        #expect(CompactTeamName.label(displayName: display, shortName: "LA Christian", abbreviation: "LCHR") == "LA Christian")
        #expect(CompactTeamName.label(displayName: display, shortName: "LA Christian", abbreviation: "LCHR", surface: .wide) == display)
    }

    @Test func wideBoundaryAtSeventyTwoCharacters() {
        let atLimit = String(repeating: "a", count: 72)
        #expect(CompactTeamName.label(displayName: atLimit, shortName: "Short", abbreviation: "AB", surface: .wide) == atLimit)

        let pastLimit = String(repeating: "a", count: 73)
        #expect(CompactTeamName.label(displayName: pastLimit, shortName: "Short", abbreviation: "AB", surface: .wide) == "Short")
    }

    @Test func wideUsableShortNameBudgetIsThirtySixCharacters() {
        let pastLimit = String(repeating: "a", count: 73)
        let atBudget = String(repeating: "b", count: 36)
        #expect(CompactTeamName.label(displayName: pastLimit, shortName: atBudget, abbreviation: "AB", surface: .wide) == atBudget)

        let overBudget = String(repeating: "b", count: 37)
        #expect(CompactTeamName.label(displayName: pastLimit, shortName: overBudget, abbreviation: "AB", surface: .wide) == "AB")
    }

    @Test func wideEmptyDisplayNameFallsBackThroughShortNameToAbbreviation() {
        #expect(CompactTeamName.label(displayName: "", shortName: "Trail Blazers", abbreviation: "POR", surface: .wide) == "Trail Blazers")
        #expect(CompactTeamName.label(displayName: " ", shortName: "", abbreviation: "POR", surface: .wide) == "POR")
    }

    @Test func wideCompetitorConvenienceUsesWideBudgets() {
        let competitor = Competitor(
            key: TeamKey(leagueID: "mens-college-basketball", teamID: "99"),
            displayName: "University of Louisiana Christian Wildcats", shortName: "LA Christian", abbreviation: "LCHR",
            location: nil, colorHex: nil, alternateColorHex: nil,
            logoURL: nil, logoDarkURL: nil, score: nil, isHome: false)
        #expect(CompactTeamName.label(for: competitor) == "LA Christian")
        #expect(CompactTeamName.label(for: competitor, surface: .wide) == "University of Louisiana Christian Wildcats")
    }
}
