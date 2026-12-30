import ESPNClient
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

    /// Every CBS affiliate matches "CBS"; only the one whose guide names both teams is known to show this game.
    @Test func guideConfirmedAffiliateRanksAheadOfOtherStations() {
        let plain = channel("CBS", quality: .fhd)
        let denver = channel("CBS 4 Denver", quality: .fhd)
        let boston = channel("CBS 7 Boston", quality: .sd, guideChannelID: "g")
        let g = lakers(broadcasts: [broadcast("CBS")])
        let content = source(
            channels: [plain, denver, boston],
            programmes: [programme("Lakers at Celtics", guideChannelID: "g", start: Self.start)])
        let result = run([g], [content])["g1"]!
        #expect(result.national.map(\.id) == [boston.id, plain.id, denver.id])
        #expect(result.best?.id == boston.id)

        // A pin is the user's own choice, so it still beats the guide.
        var overrides = MatchOverrides()
        overrides.pin(denver.id, sourceID: Fixture.sourceID, networkKey: NetworkResolver().network(for: g.broadcasts[0])!.key)
        let pinned = run([g], [content], overrides: overrides)["g1"]!
        #expect(pinned.national.map(\.id) == [denver.id, boston.id, plain.id])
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

    /// #04 downstream proof: a sparse, side-swapped live update merged by team ID leaves the
    /// matched channels/order (national alias + local affiliate + pinned override) and the
    /// favorite team identity identical to the discovery game.
    @Test func sparseSwappedLiveUpdateKeepsMatchesOverrideAndFavoriteIdentity() {
        func richCompetitor(
            _ name: String, _ abbr: String, id: String, score: String, isHome: Bool, logo: Bool = true
        ) -> Competitor {
            Competitor(
                key: TeamKey(leagueID: Fixture.nba.id, teamID: id), displayName: name,
                shortName: abbr, abbreviation: abbr, location: nil, colorHex: nil,
                alternateColorHex: nil, logoURL: logo ? URL(string: "https://example.invalid/\(id).png") : nil,
                logoDarkURL: logo ? URL(string: "https://example.invalid/\(id)-dark.png") : nil, score: score,
                isHome: isHome)
        }
        let broadcasts = [
            broadcast("ESPN"),
            Broadcast(
                name: "ABC", shortName: "ABC", callLetters: "WABC-TV", slug: nil, medium: .tv,
                isNational: false, priority: 2),
        ]
        let discovery = Game(
            id: "g1", league: Fixture.nba, startDate: Self.start, name: "Los Angeles Lakers at Boston Celtics",
            shortName: "LAL @ BOS", status: GameStatus(state: .live, shortDetail: "Q2", detail: "Q2 2:00"),
            away: richCompetitor("Los Angeles Lakers", "LAL", id: "lal", score: "99", isHome: false),
            home: richCompetitor("Boston Celtics", "BOS", id: "bos", score: "101", isHome: true),
            broadcasts: broadcasts)
        // Sparse scoreboard payload: sides reversed, no logos/broadcasts, scores travel with teams.
        let sparse = Game(
            id: "g1", league: Fixture.nba, startDate: Self.start, name: "Boston Celtics at Los Angeles Lakers",
            shortName: "BOS @ LAL", status: GameStatus(state: .live, shortDetail: "Q2", detail: "Q2 1:00"),
            away: richCompetitor("Boston", "BOS", id: "bos", score: "101", isHome: false, logo: false),
            home: richCompetitor("Los Angeles", "LAL", id: "lal", score: "102", isHome: true, logo: false),
            broadcasts: [])
        let merged = ScheduleMerge.mergingPoll(cached: [discovery], polled: [sparse]).first { $0.id == "g1" }!
        #expect(merged.home.key == discovery.home.key && merged.home.score == "101")
        #expect(merged.away.key == discovery.away.key && merged.away.score == "102")
        #expect(merged.broadcasts == discovery.broadcasts)
        #expect(merged.home.logoDarkURL == discovery.home.logoDarkURL)
        // Favorite identity is the discovery team key, untouched by the swap.
        let favorite = FavoriteTeam(
            key: discovery.home.key, displayName: discovery.home.displayName,
            abbreviation: discovery.home.abbreviation)
        #expect(merged.home.key == favorite.key)
        #expect(merged.involves(favorite.key))
        let espnA = channel("ESPN", key: "espnA")
        let sports1 = channel("Sports 1", key: "s1")
        let abc7 = channel("ABC 7 New York", key: "abc7")
        let espnB = channel("ESPN", key: "espnB", source: Self.otherSource)
        let sources = [
            source(channels: [espnA, sports1, abc7]),
            source(order: 1, id: Self.otherSource, channels: [espnB]),
        ]
        let networkKey = NetworkResolver().network(for: discovery.broadcasts[0])!.key
        var overrides = MatchOverrides()
        overrides.pin(sports1.id, sourceID: Fixture.sourceID, networkKey: networkKey)
        let before = run([discovery], sources, overrides: overrides)["g1"]!
        let after = run([merged], sources, overrides: overrides)["g1"]!
        #expect(before.national.map(\.id) == [sports1.id, espnA.id, espnB.id])
        #expect(before.local.map(\.id) == [abc7.id])
        #expect(after == before)
        #expect(after.national.first?.isPinned == true)
        #expect(after.best?.id == before.best?.id)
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
