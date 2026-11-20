import Testing
import SpotterModels
@testable import Matching

@Suite struct TeamPhraseMatcherTests {
    func run(_ text: String, away: Competitor, home: Competitor, league: League) -> TeamPhraseMatcher.Strength? {
        TeamPhraseMatcher.match(
            MatchText.tokens(text), away: TeamPhrases(away, league: league), home: TeamPhrases(home, league: league))
    }

    let lakers = competitor("Los Angeles Lakers", shortName: "Lakers", abbreviation: "LAL", location: "Los Angeles")
    let celtics = competitor("Boston Celtics", shortName: "Celtics", abbreviation: "BOS", location: "Boston")

    @Test func collegeNeedsSchoolNotMascot() {
        let montana = competitor(
            "Montana State Bobcats", shortName: "Montana St", abbreviation: "MTST", location: "Montana State",
            league: Fixture.mcbb)
        let gonzaga = competitor(
            "Gonzaga Bulldogs", shortName: "Gonzaga", abbreviation: "GONZ", location: "Gonzaga", league: Fixture.mcbb)
        #expect(run("Gonzaga vs Montana St", away: montana, home: gonzaga, league: Fixture.mcbb) == .named)
        #expect(run("Bulldogs vs Bobcats", away: montana, home: gonzaga, league: Fixture.mcbb) == nil)
        #expect(run("Gonzaga Bulldogs vs Montana State Bobcats", away: montana, home: gonzaga, league: Fixture.mcbb) == .named)
    }

    @Test func cfbScoreboardShape() {
        let kentucky = competitor("Kentucky Wildcats", shortName: "Wildcats", abbreviation: "UK", location: "Kentucky", league: Fixture.cfb)
        let clemson = competitor("Clemson Tigers", shortName: "Tigers", abbreviation: "CLEM", location: "Clemson", league: Fixture.cfb)
        #expect(run("Tigers vs Wildcats", away: kentucky, home: clemson, league: Fixture.cfb) == nil)
        #expect(run("Clemson vs Kentucky", away: kentucky, home: clemson, league: Fixture.cfb) == .named)
    }

    @Test func tennisDoubles() {
        let a = competitor("C. Harrison / N. Skupski", abbreviation: "C. Harrison / N. Skupski", league: Fixture.atp)
        let b = competitor("S. Bolelli / A. Vavassori", abbreviation: "S. Bolelli / A. Vavassori", league: Fixture.atp)
        #expect(run("Harrison/Skupski v Bolelli/Vavassori", away: a, home: b, league: Fixture.atp) == .named)
        #expect(run("Skupski v Vavassori", away: a, home: b, league: Fixture.atp) == .named)
        #expect(TeamPhrases(a, league: Fixture.atp).abbreviation == nil)
    }

    @Test func tennisSurnames() {
        let d = competitor("Novak Djokovic", league: Fixture.atp)
        let c = competitor("Carlos Alcaraz", league: Fixture.atp)
        let g = competitor("Guiomar Maristany Zuleta De Reales", league: Fixture.atp)
        #expect(run("Djokovic v Alcaraz", away: d, home: c, league: Fixture.atp) == .named)
        #expect(run("Maristany v Alcaraz", away: g, home: c, league: Fixture.atp) == .named)
        #expect(!TeamPhrases(g, league: Fixture.atp).phrases.contains(["de"]))
    }

    @Test func abbreviationRules() {
        let la = competitor("Los Angeles Dodgers", shortName: "Dodgers", abbreviation: "LA", location: "Los Angeles")
        #expect(TeamPhrases(la, league: Fixture.nba).abbreviation == nil)
        #expect(TeamPhrases(lakers, league: Fixture.nba).abbreviation == "lal")
    }

    @Test func proNames() {
        #expect(run("Los Angeles Lakers at Boston Celtics", away: lakers, home: celtics, league: Fixture.nba) == .named)
        #expect(run("Lakers vs Celtics", away: lakers, home: celtics, league: Fixture.nba) == .named)
        #expect(run("LAL @ BOS", away: lakers, home: celtics, league: Fixture.nba) == .abbreviationOnly)
        #expect(run("Lakers @ BOS", away: lakers, home: celtics, league: Fixture.nba) == .abbreviationOnly)
        #expect(run("Lakers game tonight", away: lakers, home: celtics, league: Fixture.nba) == nil)
    }

    @Test func soccerShortNames() {
        let city = competitor("Manchester City", shortName: "Man City", abbreviation: "MCI", location: "Manchester", league: Fixture.epl)
        let utd = competitor("Manchester United", shortName: "Man United", abbreviation: "MAN", location: "Manchester", league: Fixture.epl)
        #expect(run("Man City v Man United", away: city, home: utd, league: Fixture.epl) == .named)
        #expect(run("City vs United", away: city, home: utd, league: Fixture.epl) == nil)
    }

    @Test func overlappingSpansDoNotCountTwice() {
        let giants = competitor("New York Giants", shortName: "Giants", abbreviation: "NYG", location: "New York", league: Fixture.nfl)
        let jets = competitor("New York Jets", shortName: "Jets", abbreviation: "NYJ", location: "New York", league: Fixture.nfl)
        #expect(run("New York Giants", away: giants, home: jets, league: Fixture.nfl) == nil)
        #expect(run("New York Giants vs New York Jets", away: giants, home: jets, league: Fixture.nfl) == .named)
    }
}
