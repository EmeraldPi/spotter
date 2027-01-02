import Foundation
import SpotterModels
import Testing

@testable import Matching

@Suite struct TournamentMatchTests {
    static let start = Fixture.referenceDate

    static func match(
        _ away: String = "Yulia Putintseva", _ home: String = "Coco Gauff", tournament: String = "United Cup",
        id: String = "g1", state: GameState = .scheduled
    ) -> Game {
        Game(
            id: id, league: Fixture.atp, startDate: start, name: tournament, shortName: tournament,
            status: GameStatus(state: state, shortDetail: "", detail: ""),
            away: competitor(away, league: Fixture.atp), home: competitor(home, isHome: true, league: Fixture.atp),
            broadcasts: [])
    }

    static func run(
        _ games: [Game], _ channels: [Channel], _ programmes: [Programme] = [], overrides: MatchOverrides = .init(),
        now: Date = start
    ) throws -> GameMatches {
        let content = SourceContent(
            sourceID: Fixture.sourceID, sourceName: "S", order: 0, channels: channels,
            guideChannelIDs: Set(programmes.map(\.guideChannelID)), programmes: programmes)
        let index = MatchIndex(sources: [content], revision: 1)
        return try #require(MatchEngine.match(games, index: index, overrides: overrides, now: now)[games[0].id])
    }

    static func names(_ list: [StreamMatch]) -> [String] { list.map(\.channel.name) }

    @Test func tournamentRanksBelowBothPlayers() throws {
        let players = "Tennis: Coco Gauff vs Yulia Putintseva @ Jan 2 10:00 AM :Tennis  12"
        let result = try Self.run([Self.match()], [channel("4K Tennis: United Cup", quality: .uhd), channel(players)])
        #expect(Self.names(result.name) == [players, "4K Tennis: United Cup"])
        #expect(result.name.map(\.basis) == [.teams, .tournament])
        #expect(result.name.map(\.isConfirmed) == [true, false])
    }

    @Test func watchPrefersPlayersInTheNameOverATournamentListing() throws {
        let players = "Gauff vs Putintseva"
        let result = try Self.run(
            [Self.match()], [channel("Sky", guideChannelID: "sky"), channel(players)],
            [programme("Live Tennis: United Cup 2027", guideChannelID: "sky")])
        #expect(Self.names(result.guide) == ["Sky"])
        #expect(result.best?.channel.name == players)
        #expect(result.firstNonEmptyKind == .name)
        let only = try Self.run(
            [Self.match()], [channel("Sky", guideChannelID: "sky")],
            [programme("Live Tennis: United Cup 2027", guideChannelID: "sky")])
        #expect(only.best?.channel.name == "Sky")
        #expect(only.firstNonEmptyKind == .guide)
    }

    @Test func tournamentListingMustBeOnForTheMatch() throws {
        func guide(offset: TimeInterval, hours: Double = 3, state: GameState = .scheduled, now: Date = Self.start) throws -> Int {
            try Self.run(
                [Self.match(state: state)], [channel("Sky", guideChannelID: "sky")],
                [programme("Tennis: United Cup", guideChannelID: "sky", start: Self.start + offset, duration: hours * 3600)],
                now: now
            ).guide.count
        }
        #expect(try guide(offset: -3600) == 1)
        #expect(try guide(offset: 1800) == 1)
        #expect(try guide(offset: 3 * 3600) == 0)
        #expect(try guide(offset: -4 * 3600) == 0)
        #expect(try guide(offset: 3 * 3600, state: .live, now: Self.start + 4 * 3600) == 1)
    }

    @Test func otherMatchupsReplaysAndOtherSportsAreNotTournamentMatches() throws {
        let channels = [
            channel("Tennis: United Cup - Bencic vs Korpatsch"), channel("Soccer: United Cup"), channel("United Cup"),
        ]
        #expect(try Self.run([Self.match()], channels).name.isEmpty)
        let guide = try Self.run(
            [Self.match()], [channel("A", guideChannelID: "a"), channel("B", guideChannelID: "b")],
            [
                programme("Tennis: United Cup Highlights", guideChannelID: "a"),
                programme("Tennis: United Cup", guideChannelID: "b", subtitle: "Bencic v Korpatsch"),
            ]
        ).guide
        #expect(guide.isEmpty)
    }

    @Test func sponsorsAreNotNeeded() throws {
        let brisbane = Self.match(tournament: "Brisbane International presented by ANZ")
        #expect(try Self.run([brisbane], [channel("Brisbane International Court 1")]).name.count == 1)
        let madrid = Self.match(tournament: "Mutua Madrid Open")
        #expect(try Self.run([madrid], [channel("Tennis: Madrid Open")]).name.count == 1)
    }

    @Test func genericTennisChannelsStayApart() throws {
        let generic = ["US| TENNIS 05 [EVENT ONLY]", "TC+ 5"]
        let channels = [
            channel(generic[0]), channel(generic[1], group: "US| TENNIS"),
            channel("Tennis: M Chwalinska J Zielinski vs B Bencic J Paul @ Jan 1 15:03 PM :Tennis  05"),
            channel("TC+ 2: 12/02 2:00pm,De Minaur, Alex - Wawrinka, Stan", group: "US| TENNIS"),
            channel("Tennis: Brisbane International Court 1"), channel("Golf 1", group: "Golf and Tennis"),
            channel("Women's Tennis"), channel("ESPN"),
        ]
        let other = Self.match("A Player", "B Player", tournament: "Brisbane International presented by ANZ", id: "g2")
        let result = try Self.run([Self.match(), other], channels)
        #expect(Self.names(result.tennisChannels) == generic)
        #expect(result.tennisChannels.allSatisfy { $0.basis == .sport && !$0.isConfirmed })
        #expect(result.streamCount == 0)
        #expect(result.best == nil)
        #expect(!result.isEmpty)
        #expect(GameMatches.empty(gameID: "x").isEmpty)
    }

    @Test func wrongGameHidesAGenericChannelAndListedOnesAreNotRepeated() throws {
        let hidden = channel("Tennis 1"), cup = channel("Tennis United Cup")
        let result = try Self.run(
            [Self.match()], [hidden, channel("Tennis 2"), cup],
            overrides: MatchOverrides(pins: [], exclusions: [GameExclusion(gameID: "g1", channelID: hidden.id, createdAt: Self.start)]))
        #expect(Self.names(result.tennisChannels) == ["Tennis 2"])
        #expect(Self.names(result.name) == [cup.name])
    }

    @Test func otherSportsAndFinishedMatchesGetNoTennisChannels() throws {
        let nba = game(away: competitor("Los Angeles Lakers"), home: competitor("Boston Celtics", isHome: true))
        #expect(try Self.run([nba], [channel("Tennis 1")]).isEmpty)
        #expect(try Self.run([Self.match(state: .final)], [channel("Tennis 1")]).isEmpty)
    }

    @Test func signatureFollowsTheTournamentName() {
        #expect(MatchSignature.of([Self.match()]) != MatchSignature.of([Self.match(tournament: "ASB Classic")]))
    }
}
