import Foundation
import SpotterModels
import Testing

@testable import Matching

@Suite struct NameMatcherTests {
    static let mlb = League(id: "baseball/mlb", sport: .baseball, slug: "mlb", name: "MLB", abbreviation: "MLB")

    static let lakersCeltics = game(
        away: competitor("Los Angeles Lakers", abbreviation: "LAL", location: "Los Angeles"),
        home: competitor("Boston Celtics", abbreviation: "BOS", location: "Boston", isHome: true))

    static func index(_ channels: [Channel]) -> NameIndex {
        NameIndex(
            sources: [
                SourceContent(
                    sourceID: Fixture.sourceID, sourceName: "S", order: 0, channels: channels, guideChannelIDs: [],
                    programmes: [])
            ])
    }

    @Test func abbreviationOnlyWithSupportingHint() {
        let idx = Self.index([channel("NBA LEAGUE PASS 07 | LAL vs BOS")])
        let result = NameMatcher.candidates(for: Self.lakersCeltics, in: idx)
        #expect(result == [NameCandidate(sourceIndex: 0, channelIndex: 0, score: 95)])
    }

    @Test func abbreviationOnlyNeutralScores80() {
        let idx = Self.index([channel("Event 07 | LAL vs BOS")])
        #expect(NameMatcher.candidates(for: Self.lakersCeltics, in: idx).map(\.score) == [80])
    }

    @Test func namedEventChannelScores100() {
        let idx = Self.index([channel("PPV 3: Lakers @ Celtics")])
        #expect(NameMatcher.candidates(for: Self.lakersCeltics, in: idx).map(\.score) == [100])
    }

    @Test func bracketedTextIsKept() {
        let idx = Self.index([channel("ESPN+ 05 (Lakers vs Celtics)")])
        #expect(NameMatcher.candidates(for: Self.lakersCeltics, in: idx).count == 1)
    }

    @Test func oneTeamOnlyDoesNotMatch() {
        let idx = Self.index([channel("Lakers TV 24/7"), channel("ESPN")])
        #expect(NameMatcher.candidates(for: Self.lakersCeltics, in: idx).isEmpty)
    }

    @Test func groupHintSeparatesSports() {
        let nfl = game(
            id: "nfl", league: Fixture.nfl,
            away: competitor("Arizona Cardinals", location: "Arizona", league: Fixture.nfl),
            home: competitor("New York Giants", location: "New York", isHome: true, league: Fixture.nfl))
        let mlb = game(
            id: "mlb", league: Self.mlb,
            away: competitor("St. Louis Cardinals", location: "St. Louis", league: Self.mlb),
            home: competitor("San Francisco Giants", location: "San Francisco", isHome: true, league: Self.mlb))
        let idx = Self.index([channel("Cardinals vs Giants", group: "NFL Game Pass")])
        #expect(NameMatcher.candidates(for: nfl, in: idx).map(\.score) == [115])
        #expect(NameMatcher.candidates(for: mlb, in: idx).isEmpty)
    }

    @Test func womensChannelsMatchWTAButNotATP() {
        let idx = Self.index([channel("Women's Tennis: Gadecki vs Noha Akugue")])
        func match(_ slug: String) -> Game {
            let tour = league(slug, sport: .tennis, abbreviation: slug.uppercased())
            return game(
                league: tour, away: competitor("Olivia Gadecki", league: tour),
                home: competitor("Noma Noha Akugue", isHome: true, league: tour))
        }
        #expect(NameMatcher.candidates(for: match("wta"), in: idx).map(\.score) == [115])
        #expect(NameMatcher.candidates(for: match("atp"), in: idx).isEmpty)
    }

    @Test func candidatesAreSortedAndPerSource() {
        let a = channel("Lakers vs Celtics 1")
        let b = channel("NBA: Lakers vs Celtics 2")
        let other = SourceContent(
            sourceID: Fixture.sourceID, sourceName: "T", order: 1, channels: [b], guideChannelIDs: [], programmes: [])
        let first = SourceContent(
            sourceID: Fixture.sourceID, sourceName: "S", order: 0, channels: [a], guideChannelIDs: [], programmes: [])
        let result = NameMatcher.candidates(for: Self.lakersCeltics, in: NameIndex(sources: [first, other]))
        #expect(result.map(\.sourceIndex) == [1, 0])
        #expect(result.map(\.score) == [115, 100])
    }

    @Test func channelIndexIsLocalToItsSource() {
        func source(_ order: Int, _ channels: [Channel]) -> SourceContent {
            SourceContent(
                sourceID: Fixture.sourceID, sourceName: "S\(order)", order: order, channels: channels,
                guideChannelIDs: [], programmes: [])
        }
        let first = source(0, [channel("ESPN"), channel("CNN"), channel("PPV 3: Lakers @ Celtics"), channel("HBO")])
        let second = source(
            1, [channel("Fox"), channel("NBC"), channel("ABC"), channel("NBA: LAL vs BOS"), channel("TNT")])
        let result = NameMatcher.candidates(for: Self.lakersCeltics, in: NameIndex(sources: [first, second]))
        #expect(
            result == [
                NameCandidate(sourceIndex: 1, channelIndex: 3, score: 95),
                NameCandidate(sourceIndex: 0, channelIndex: 2, score: 100),
            ].sorted { $0.score > $1.score })
    }
}
