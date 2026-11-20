import Testing
import SpotterModels
@testable import Matching

@Suite struct MatchTextTests {
    @Test func tokensFoldDiacriticsAndCase() {
        #expect(MatchText.tokens("Atlético Madrid vs. Man Utd") == ["atletico", "madrid", "vs", "man", "utd"])
    }

    @Test func tokensMapPlusAndAmpersand() {
        #expect(MatchText.tokens("ESPN+") == ["espn", "plus"])
        #expect(MatchText.tokens("Texas A&M") == ["texas", "a", "and", "m"])
    }

    @Test func firstSentenceStopsAtSentenceEnd() {
        #expect(MatchText.firstSentence("Lakers host Celtics. Replay of 2008.") == "Lakers host Celtics.")
        #expect(MatchText.firstSentence("Who wins? Find out.") == "Who wins?")
        #expect(MatchText.firstSentence("Line one\nLine two") == "Line one")
        #expect(MatchText.firstSentence("No end here") == "No end here")
    }

    @Test func firstSentenceSkipsAbbreviationPeriods() {
        #expect(
            MatchText.firstSentence("St. Louis Cardinals vs. Chicago Cubs. Live.")
                == "St. Louis Cardinals vs. Chicago Cubs.")
        #expect(
            MatchText.firstSentence("J. Prochazka vs. A. Stirling. Main event.") == "J. Prochazka vs. A. Stirling.")
    }

    @Test func stopwords() {
        #expect(MatchText.isStopword("la"))
        #expect(MatchText.isStopword("x"))
        #expect(MatchText.isStopword("ppv"))
        #expect(!MatchText.isStopword("lal"))
    }

    @Test func sportHints() {
        #expect(SportWords.hint(["mlb", "baseball"], sport: .football, league: Fixture.nfl) == .conflicting)
        #expect(SportWords.hint(["nfl", "football"], sport: .football, league: Fixture.nfl) == .supporting)
        #expect(SportWords.hint(["premier", "league", "football"], sport: .soccer, league: Fixture.epl) == .supporting)
        #expect(SportWords.hint(["football"], sport: .soccer, league: Fixture.epl) == .supporting)
        #expect(SportWords.hint(["football"], sport: .football, league: Fixture.nfl) == .supporting)
        #expect(SportWords.hint(["lakers"], sport: .basketball, league: Fixture.nba) == .neutral)
    }

    @Test func mensWomensConflict() {
        #expect(SportWords.hint(["ncaaw", "duke"], sport: .basketball, league: Fixture.mcbb) == .conflicting)
        #expect(SportWords.hint(["womens", "basketball"], sport: .basketball, league: Fixture.mcbb) == .conflicting)
        #expect(SportWords.hint(["wnba"], sport: .basketball, league: Fixture.nba) == .conflicting)
        #expect(SportWords.hint(["mens", "basketball"], sport: .basketball, league: Fixture.wnba) == .conflicting)
        #expect(SportWords.hint(["wnba", "basketball"], sport: .basketball, league: Fixture.wnba) == .supporting)
    }
}
