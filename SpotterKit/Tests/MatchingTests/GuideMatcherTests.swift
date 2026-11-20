import ESPNClient
import Foundation
import SpotterModels
import Testing

@testable import Matching

@Suite struct GuideMatcherTests {
    static let start = Fixture.referenceDate
    static let now = start.addingTimeInterval(-3600)
    static let mlb = league("mlb", sport: .baseball, abbreviation: "MLB")

    func hours(_ value: Double) -> TimeInterval { value * 3600 }

    func source(
        order: Int = 0, id: SourceID = Fixture.sourceID, channels: [Channel], programmes: [Programme],
        guideIDs: Set<String>? = nil
    ) -> SourceContent {
        SourceContent(
            sourceID: id, sourceName: "S\(order)", order: order, channels: channels,
            guideChannelIDs: guideIDs ?? Set(programmes.map(\.guideChannelID)), programmes: programmes)
    }

    func nbaGame(start: Date = GuideMatcherTests.start) -> Game {
        game(
            start: start, away: competitor("Los Angeles Lakers", abbreviation: "LAL", location: "Los Angeles"),
            home: competitor("Boston Celtics", abbreviation: "BOS", location: "Boston"))
    }

    func candidates(_ game: Game, _ sources: [SourceContent], now: Date = GuideMatcherTests.now) -> [GuideCandidate] {
        GuideMatcher.candidates(for: game, in: GuideIndex(sources: sources), now: now)
    }

    func linked(_ name: String = "Ch", guide: String = "guide1") -> Channel { channel(name, guideChannelID: guide) }

    // MARK: Review focus 2

    @Test func mlbListingMatchesOnlyTheMLBGame() {
        let nfl = game(
            id: "nfl", league: Fixture.nfl, start: Self.start,
            away: competitor("Arizona Cardinals", location: "Arizona", league: Fixture.nfl),
            home: competitor("New York Giants", location: "New York", league: Fixture.nfl))
        let mlbGame = game(
            id: "mlb", league: Self.mlb, start: Self.start,
            away: competitor("St. Louis Cardinals", location: "St. Louis", league: Self.mlb),
            home: competitor("San Francisco Giants", location: "San Francisco", league: Self.mlb))
        let p = programme(
            "MLB Baseball: Cardinals at Giants", start: Self.start, categories: ["Baseball"])
        let sources = [source(channels: [linked()], programmes: [p])]
        #expect(candidates(nfl, sources).isEmpty)
        #expect(candidates(mlbGame, sources).count == 1)
    }

    @Test func listingWithoutLeagueWordMatchesBothCloserStartRanksHigher() {
        let nfl = game(
            id: "nfl", league: Fixture.nfl, start: Self.start,
            away: competitor("Arizona Cardinals", location: "Arizona", league: Fixture.nfl),
            home: competitor("New York Giants", location: "New York", league: Fixture.nfl))
        let mlbGame = game(
            id: "mlb", league: Self.mlb, start: Self.start.addingTimeInterval(hours(1)),
            away: competitor("St. Louis Cardinals", location: "St. Louis", league: Self.mlb),
            home: competitor("San Francisco Giants", location: "San Francisco", league: Self.mlb))
        let p = programme("Cardinals at Giants", start: Self.start)
        let sources = [source(channels: [linked()], programmes: [p])]
        let a = candidates(nfl, sources)
        let b = candidates(mlbGame, sources)
        #expect(a.count == 1 && b.count == 1)
        #expect(a[0].score > b[0].score)
    }

    // MARK: Review focus 3

    @Test func liveAiringBeatsLaterReplayAndExclusionsApply() {
        let live = programme("Lakers at Celtics", guideChannelID: "live", start: Self.start)
        let replay = programme(
            "Lakers at Celtics Replay", guideChannelID: "replay", start: Self.start.addingTimeInterval(hours(4)))
        let ended = programme(
            "Lakers at Celtics", guideChannelID: "ended", start: Self.start.addingTimeInterval(-hours(3)),
            duration: hours(1))
        let late = programme(
            "Lakers at Celtics", guideChannelID: "late", start: Self.start.addingTimeInterval(hours(5)))
        let oneTeam = programme("Lakers Pregame", guideChannelID: "one", start: Self.start)
        let channels = ["live", "replay", "ended", "late", "one"].map { linked($0, guide: $0) }
        let result = candidates(nbaGame(), [source(channels: channels, programmes: [live, replay, ended, late, oneTeam])])
        #expect(Set(result.map(\.programme.guideChannelID)) == ["live", "replay"])
        let scores = Dictionary(uniqueKeysWithValues: result.map { ($0.programme.guideChannelID, $0.score) })
        #expect(scores["live"]! > scores["replay"]!)
    }

    // MARK: Review focus 4

    @Test func danglingGuideChannelIDGetsNoMatch() {
        let p = programme("Lakers at Celtics", guideChannelID: "guide1")
        let result = candidates(nbaGame(), [source(channels: [linked()], programmes: [p], guideIDs: [])])
        #expect(result.isEmpty)
    }

    @Test func sameGuideIDInTwoSourcesStaysSeparate() {
        let idB = SourceID.new()
        let a = programme("Lakers at Celtics", guideChannelID: "espn.us", start: Self.start)
        let b = programme("Something Else", guideChannelID: "espn.us", start: Self.start)
        let sourceA = source(
            order: 0, channels: [channel("A ESPN", guideChannelID: "espn.us")], programmes: [a])
        let sourceB = source(
            order: 1, id: idB, channels: [channel("B ESPN", source: idB, guideChannelID: "espn.us")], programmes: [b])
        let result = candidates(nbaGame(), [sourceA, sourceB])
        #expect(result.count == 1)
        #expect(result[0].sourceIndex == 0 && result[0].channelIndex == 0)
    }

    @Test func variantsLinkedToOneGuideChannelAllAppear() {
        let p = programme("Lakers at Celtics", guideChannelID: "espn.us")
        let channels = ["ESPN", "ESPN HD", "ESPN FHD backup"].map { channel($0, guideChannelID: "espn.us") }
        let result = candidates(nbaGame(), [source(channels: channels, programmes: [p])])
        #expect(Set(result.map(\.channelIndex)) == [0, 1, 2])
    }

    // MARK: Other rules

    @Test func teamsInSecondSentenceOnlyDoesNotMatch() {
        let p = programme("Evening Sports", start: Self.start, summary: "Tonight's slate. Lakers at Celtics later.")
        #expect(candidates(nbaGame(), [source(channels: [linked()], programmes: [p])]).isEmpty)
    }

    @Test func teamsInSubtitleAndFirstSentenceCount() {
        let p = programme("NBA Basketball", start: Self.start, subtitle: "Lakers at Celtics")
        #expect(candidates(nbaGame(), [source(channels: [linked()], programmes: [p])]).count == 1)
    }

    @Test func basketballCategorySupportsNBAGame() {
        let plain = programme("Lakers at Celtics", guideChannelID: "a", start: Self.start)
        let cat = programme("Lakers at Celtics", guideChannelID: "b", start: Self.start, categories: ["Basketball"])
        let channels = [linked("a", guide: "a"), linked("b", guide: "b")]
        let result = candidates(nbaGame(), [source(channels: channels, programmes: [plain, cat])])
        let scores = Dictionary(uniqueKeysWithValues: result.map { ($0.programme.guideChannelID, $0.score) })
        #expect(scores["a"] == 100)
        #expect(scores["b"] == 115)
    }

    @Test func conflictingSportIsExcluded() {
        let p = programme("Lakers at Celtics", start: Self.start, categories: ["Hockey"])
        #expect(candidates(nbaGame(), [source(channels: [linked()], programmes: [p])]).isEmpty)
    }

    @Test func oneCandidatePerChannelKeepsBestProgramme() {
        let worse = programme("Lakers at Celtics Replay", start: Self.start)
        let better = programme("Lakers at Celtics", start: Self.start.addingTimeInterval(hours(1)))
        let result = candidates(nbaGame(), [source(channels: [linked()], programmes: [worse, better])])
        #expect(result.count == 1)
        #expect(result[0].programme.title == "Lakers at Celtics")
    }

    @Test func liveTokenAndReplayPenaltyScores() {
        let live = programme("LIVE: Lakers at Celtics", guideChannelID: "a", start: Self.start)
        let replay = programme("Lakers at Celtics", guideChannelID: "b", start: Self.start, subtitle: "Encore")
        let channels = [linked("a", guide: "a"), linked("b", guide: "b")]
        let result = candidates(nbaGame(), [source(channels: channels, programmes: [live, replay])])
        let scores = Dictionary(uniqueKeysWithValues: result.map { ($0.programme.guideChannelID, $0.score) })
        #expect(scores["a"] == 110)
        #expect(scores["b"] == 40)
    }

    @Test func replayWordInLaterSentenceIsNotPenalised() {
        let p = programme(
            "Basketball", start: Self.start, summary: "Lakers vs. Celtics. Replay of the 2008 Finals.")
        let result = candidates(nbaGame(), [source(channels: [linked()], programmes: [p])])
        #expect(result.count == 1)
        #expect(result[0].score == 115)
    }

    @Test func startOffsetPenaltyIsCapped() {
        let p = programme("Lakers at Celtics", start: Self.start.addingTimeInterval(hours(2)))
        let result = candidates(nbaGame(), [source(channels: [linked()], programmes: [p])])
        #expect(result[0].score == 100 - 15)
    }

    @Test func abbreviationOnlyMatchLosesTwenty() {
        let p = programme("LAL vs BOS", start: Self.start)
        let result = candidates(nbaGame(), [source(channels: [linked()], programmes: [p])])
        #expect(result.count == 1)
        #expect(result[0].score == 80)
    }

    func ufcCard() throws -> Game {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .appending(path: "ESPNClientTests/Fixtures/header-mma-discovery.json")
        let games = try ESPNHeaderDecoder.decode(Data(contentsOf: url))
        guard let card = games.first else { throw CocoaError(.fileReadCorruptFile) }
        return card
    }

    func ufcScore(offsetHours: Double) throws -> Int? {
        let card = try ufcCard()
        let p = programme(
            "UFC Fight Night: Procházka vs. Stirling", start: card.startDate.addingTimeInterval(hours(offsetHours)),
            duration: hours(3))
        let result = candidates(
            card, [source(channels: [linked()], programmes: [p])], now: card.startDate.addingTimeInterval(-3600))
        return result.first?.score
    }

    @Test func realUFCCardMatchesMainEventListing() throws {
        // 100 + 15 (ufc) − 15 (2 h past the 3 h grace = 120 min / 8).
        #expect(try ufcScore(offsetHours: 5) == 100)
    }

    @Test func cardStartAtGraceEdgeHasNoPenalty() throws {
        #expect(try ufcScore(offsetHours: 3) == 115)
        #expect(try ufcScore(offsetHours: 0) == 115)
    }

    @Test func cardStartBeforeGameStartIsPenalisedFromGameStart() throws {
        // 60 min / 8 = 7.
        #expect(try ufcScore(offsetHours: -1) == 108)
    }
}
