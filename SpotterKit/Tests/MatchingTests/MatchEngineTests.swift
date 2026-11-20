import Foundation
import SpotterModels
import Testing

@testable import Matching

@Suite struct MatchEngineTests {
    static let start = Fixture.referenceDate
    static let now = start.addingTimeInterval(-3600)
    static let otherSource = SourceID(rawValue: UUID(uuidString: "22222222-2222-2222-2222-222222222222")!)

    func source(
        order: Int = 0, id: SourceID = Fixture.sourceID, channels: [Channel], programmes: [Programme] = []
    ) -> SourceContent {
        SourceContent(
            sourceID: id, sourceName: "S\(order)", order: order, channels: channels,
            guideChannelIDs: Set(programmes.map(\.guideChannelID)), programmes: programmes)
    }

    func lakers(
        id: String = "g1", start: Date = MatchEngineTests.start, state: GameState = .scheduled,
        broadcasts: [Broadcast] = [broadcast("ESPN")]
    ) -> Game {
        game(
            id: id, start: start, state: state,
            away: competitor("Los Angeles Lakers", abbreviation: "LAL", location: "Los Angeles"),
            home: competitor("Boston Celtics", abbreviation: "BOS", location: "Boston"), broadcasts: broadcasts)
    }

    func run(
        _ games: [Game], _ sources: [SourceContent], overrides: MatchOverrides = MatchOverrides()
    ) -> [String: GameMatches] {
        MatchEngine.match(games, index: MatchIndex(sources: sources, revision: 1), overrides: overrides, now: Self.now)
    }

    func stream(
        _ name: String, quality: StreamQuality = .unknown, backup: Bool = false, order: Int = 0, score: Int = 100,
        pinned: Bool = false
    ) -> StreamMatch {
        let base = channel(name, quality: quality)
        let c = Channel(
            id: base.id, sourceID: base.sourceID, name: name, normalizedName: base.normalizedName, quality: quality,
            isBackup: backup, streamURL: base.streamURL)
        return StreamMatch(
            channel: c, sourceName: "S", sourceOrder: order, kind: .broadcast, score: score, network: nil,
            programme: nil, isPinned: pinned)
    }

    @Test func alsoInTagsAcrossBroadcastAndGuide() {
        let espn = channel("ESPN", guideChannelID: "g")
        let content = source(
            channels: [espn], programmes: [programme("Lakers at Celtics", guideChannelID: "g", start: Self.start)])
        let matches = run([lakers()], [content])["g1"]!
        #expect(matches.national.map(\.id) == [espn.id])
        #expect(matches.national.first?.alsoIn == [.guide])
        #expect(matches.guide.first?.alsoIn == [.broadcast])
        #expect(matches.guide.first?.programme != nil)
    }

    @Test func exclusionAppliesToOneGameOnly() {
        let espn = channel("ESPN", guideChannelID: "g")
        let named = channel("Lakers vs Celtics")
        let content = source(
            channels: [espn, named], programmes: [programme("Lakers at Celtics", guideChannelID: "g", start: Self.start)])
        var overrides = MatchOverrides()
        overrides.exclude(espn.id, gameID: "g1", now: Self.now)
        overrides.exclude(named.id, gameID: "g1", now: Self.now)
        let two = [lakers(id: "g1"), lakers(id: "g2", start: Self.start.addingTimeInterval(86400))]
        let result = run(two, [content], overrides: overrides)
        let first = result["g1"]!
        #expect(first.national.isEmpty && first.guide.isEmpty && first.name.isEmpty)
        #expect(result["g2"]!.national.map(\.id) == [espn.id])
    }

    @Test func pinRanksFirstForItsSourceOnly() {
        let sports1 = channel("Sports 1", key: "s1")
        let espnA = channel("ESPN", key: "espnA")
        let espnB = channel("ESPN", key: "espnB", source: Self.otherSource)
        let a = source(channels: [espnA, sports1])
        let b = source(order: 1, id: Self.otherSource, channels: [espnB])
        let g = lakers()
        let key = NetworkResolver().network(for: g.broadcasts[0])!.key
        var overrides = MatchOverrides()
        overrides.pin(sports1.id, sourceID: Fixture.sourceID, networkKey: key)
        let national = run([g], [a, b], overrides: overrides)["g1"]!.national
        #expect(national.map(\.id) == [sports1.id, espnA.id, espnB.id])
        #expect(national.map(\.isPinned) == [true, false, false])
        #expect(national.first?.network?.key == key)
    }

    @Test func pinOfAlreadyMatchedChannelIsNotDuplicated() {
        let espn = channel("ESPN")
        let g = lakers()
        let key = NetworkResolver().network(for: g.broadcasts[0])!.key
        var overrides = MatchOverrides()
        overrides.pin(espn.id, sourceID: Fixture.sourceID, networkKey: key)
        let national = run([g], [source(channels: [espn])], overrides: overrides)["g1"]!.national
        #expect(national.count == 1 && national[0].isPinned)
    }

    @Test func staleOverridesAreIgnored() {
        let espn = channel("ESPN")
        let g = lakers()
        let key = NetworkResolver().network(for: g.broadcasts[0])!.key
        var overrides = MatchOverrides()
        overrides.pin(
            ChannelID(sourceID: Fixture.sourceID, key: "gone"), sourceID: Fixture.sourceID, networkKey: key)
        overrides.pin(
            ChannelID(sourceID: Self.otherSource, key: "x"), sourceID: Self.otherSource, networkKey: key)
        overrides.exclude(espn.id, gameID: "unknown-game", now: Self.now)
        let result = run([g], [source(channels: [espn])], overrides: overrides)
        #expect(result.count == 1)
        #expect(result["g1"]!.national.map(\.id) == [espn.id])
        #expect(result["g1"]!.national.first?.isPinned == false)
        #expect(result["g1"]!.local.isEmpty)
    }

    @Test func gamesWithoutMatchesGetEmpty() {
        let result = run([lakers()], [])
        #expect(result["g1"] == GameMatches.empty(gameID: "g1"))
    }

    @Test func nationalWinsOverLocalAndListsHoldChannelsOnce() {
        let espn = channel("ESPN")
        let g = lakers(broadcasts: [broadcast("ESPN"), broadcast("ESPN", national: false, priority: 2)])
        let result = run([g], [source(channels: [espn])])["g1"]!
        #expect(result.national.map(\.id) == [espn.id])
        #expect(result.local.isEmpty)
    }

    @Test func rankingOrder() {
        let sorted = [
            stream("sd", quality: .sd), stream("unk"), stream("hd", quality: .hd), stream("fhd", quality: .fhd),
        ].sorted(by: MatchRanking.ranksAhead).map(\.channel.name)
        #expect(sorted == ["fhd", "hd", "unk", "sd"])
        #expect(MatchRanking.ranksAhead(stream("a"), stream("b", backup: true)))
        #expect(!MatchRanking.ranksAhead(stream("a", backup: true), stream("b")))
        #expect(MatchRanking.ranksAhead(stream("z", order: 0), stream("a", order: 1)))
        #expect(MatchRanking.ranksAhead(stream("a"), stream("b")))
        #expect(MatchRanking.ranksAhead(stream("z", score: 100), stream("a", score: 90)))
        #expect(MatchRanking.ranksAhead(stream("z", score: 10, pinned: true), stream("a", score: 90)))
    }

    @Test func engineRanksByQualityBackupAndSource() {
        let hd = channel("ESPN", key: "hd", quality: .hd)
        let sd = channel("ESPN", key: "sd", quality: .sd)
        let other = channel("ESPN", key: "o", source: Self.otherSource, quality: .hd)
        let result = run(
            [lakers()],
            [source(channels: [sd, hd]), source(order: 1, id: Self.otherSource, channels: [other])])["g1"]!
        #expect(result.national.map(\.id) == [hd.id, other.id, sd.id])
        #expect(result.best?.id == hd.id)
    }

    @Test func bestFallsThroughLists() {
        let named = channel("Lakers vs Celtics")
        let result = run([lakers(broadcasts: [])], [source(channels: [named])])["g1"]!
        #expect(result.best?.id == named.id)
    }

    @Test func eventChannelGoesToEarliestUpcomingGame() {
        let event = channel("PPV 3: Lakers @ Celtics")
        let content = source(channels: [event])
        let today = lakers(id: "today", broadcasts: [])
        let tomorrow = lakers(id: "tomorrow", start: Self.start.addingTimeInterval(86400), broadcasts: [])
        var result = run([tomorrow, today], [content])
        #expect(result["today"]!.name.map(\.id) == [event.id])
        #expect(result["tomorrow"]!.name.isEmpty)

        let finalToday = lakers(id: "today", state: .final, broadcasts: [])
        result = run([finalToday, tomorrow], [content])
        #expect(result["today"]!.name.isEmpty)
        #expect(result["tomorrow"]!.name.map(\.id) == [event.id])

        let finalTomorrow = lakers(
            id: "tomorrow", start: Self.start.addingTimeInterval(86400), state: .final, broadcasts: [])
        result = run([finalToday, finalTomorrow], [content])
        #expect(result["today"]!.name.isEmpty && result["tomorrow"]!.name.isEmpty)
    }

    @Test func signatureIgnoresScoresButNotBroadcasts() {
        let g = lakers()
        let scored = Game(
            id: g.id, league: g.league, startDate: g.startDate, name: g.name, shortName: g.shortName,
            status: GameStatus(state: .scheduled, shortDetail: "Q2 3:00", detail: "x"),
            away: competitor("Los Angeles Lakers", abbreviation: "LAL", location: "Los Angeles"),
            home: competitor("Boston Celtics", abbreviation: "BOS", location: "Boston"), broadcasts: g.broadcasts)
        #expect(MatchSignature.of([g]) == MatchSignature.of([scored]))
        func withScores(_ c: Competitor, _ score: String) -> Competitor {
            Competitor(
                key: c.key, displayName: c.displayName, shortName: c.shortName, abbreviation: c.abbreviation,
                location: c.location, colorHex: c.colorHex, alternateColorHex: c.alternateColorHex,
                logoURL: c.logoURL, logoDarkURL: c.logoDarkURL, score: score, isHome: c.isHome)
        }
        let scoreOnly = Game(
            id: g.id, league: g.league, startDate: g.startDate, name: g.name, shortName: g.shortName, status: g.status,
            away: withScores(g.away, "101"), home: withScores(g.home, "99"), broadcasts: g.broadcasts)
        #expect(MatchSignature.of([g]) == MatchSignature.of([scoreOnly]))
        let more = lakers(broadcasts: [broadcast("ESPN"), broadcast("TNT")])
        #expect(MatchSignature.of([g]) != MatchSignature.of([more]))
    }

    @Test func offMainMatchesSync() async {
        let espn = channel("ESPN")
        let content = [source(channels: [espn])]
        let index = await MatchEngine.buildIndexOffMain(content, revision: 7)
        #expect(index.revision == 7)
        let result = await MatchEngine.matchOffMain([lakers()], index: index, overrides: MatchOverrides(), now: Self.now)
        #expect(result["g1"]?.national.map(\.id) == [espn.id])
    }
}
