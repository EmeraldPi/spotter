import Foundation
import Matching
import Playback
import SpotterModels
import Testing
@testable import Spotter

@Suite struct GamePlaybackEntryTests {
    private static func match(_ key: String, kind: MatchKind) -> StreamMatch {
        StreamMatch(
            channel: PlaybackAppFixtures.channel(key), sourceName: "Source", sourceOrder: 0, kind: kind, score: 100,
            network: nil, programme: nil)
    }

    private static func matches(
        national: [String] = [], local: [String] = [], guide: [String] = [], name: [String] = []
    ) -> GameMatches {
        GameMatches(
            gameID: "1",
            national: national.map { match($0, kind: .broadcast) },
            local: local.map { match($0, kind: .broadcast) },
            guide: guide.map { match($0, kind: .guide) },
            name: name.map { match($0, kind: .name) })
    }

    private static var game: Game {
        let league = League(id: "basketball/nba", sport: .basketball, slug: "nba", name: "NBA", abbreviation: "NBA")
        func competitor(_ id: String, home: Bool) -> Competitor {
            Competitor(
                key: TeamKey(leagueID: league.id, teamID: id), displayName: "Team \(id)", shortName: id,
                abbreviation: id, location: nil, colorHex: nil, alternateColorHex: nil, logoURL: nil,
                logoDarkURL: nil, score: nil, isHome: home)
        }
        return Game(
            id: "1", league: league, startDate: Date(timeIntervalSince1970: 0), name: "A at B", shortName: "A @ B",
            status: GameStatus(state: .scheduled, shortDetail: "7:00 PM", detail: "7:00 PM ET"),
            away: competitor("A", home: false), home: competitor("B", home: true), broadcasts: [])
    }

    private static func names(_ request: PlaybackRequest) -> [String] {
        request.queue.remainingCandidates.map(\.channel.name)
    }

    @Test func watchStartsFirstNationalNotALaterRow() throws {
        let all = Self.matches(national: ["n"], local: ["l1", "l2"])
        let request = try #require(GamePlaybackEntry.watch(game: Self.game, matches: all))
        #expect(request.queue.current.channel.name == "n")
    }

    @Test func emptyOrMissingMatchesGiveNoWatch() {
        #expect(GamePlaybackEntry.watch(game: Self.game, matches: nil) == nil)
        #expect(GamePlaybackEntry.watch(game: Self.game, matches: Self.matches()) == nil)
    }

    @Test func secondLocalRowStartsThatRowNotBest() {
        let all = Self.matches(national: ["n"], local: ["l1", "l2", "l3"])
        let tapped = all.local[1]
        for request in [
            GamePlaybackEntry.play(game: Self.game, match: tapped, matches: all),
            GamePlaybackEntry.add(game: Self.game, match: tapped, matches: all),
        ] {
            #expect(request.kind == .broadcast)
            #expect(request.queue.current.channel.name == "l2")
            #expect(Self.names(request) == ["n", "l1", "l2", "l3"].filter { ["l2", "l3"].contains($0) })
            #expect(request.game?.id == "1")
        }
    }

    @Test func secondGuideRowKeepsGuideSuccessors() {
        let all = Self.matches(national: ["n"], guide: ["g1", "g2", "g3"])
        let request = GamePlaybackEntry.add(game: Self.game, match: all.guide[1], matches: all)
        #expect(request.kind == .guide)
        #expect(request.queue.current.channel.name == "g2")
        #expect(Self.names(request) == ["g2", "g3"])
    }

    @Test func duplicateChannelIsQueuedOnce() {
        let all = Self.matches(national: ["dup"], local: ["dup", "l"])
        let request = GamePlaybackEntry.play(game: Self.game, match: all.local[0], matches: all)
        #expect(Self.names(request).filter { $0 == "dup" }.count == 1)
    }

    @Test func vanishedRowKeepsTappedSnapshot() {
        let all = Self.matches(guide: ["g1"])
        let gone = Self.match("gone", kind: .guide)
        let request = GamePlaybackEntry.add(game: Self.game, match: gone, matches: all)
        #expect(request.queue.current.channel.name == "gone")
    }

    @MainActor @Test func plusRowPassesThroughToTheCoordinatorQueue() async {
        let env = PlaybackEnv()
        env.ready()
        let all = Self.matches(local: ["l1", "l2"])
        let request = GamePlaybackEntry.add(game: Self.game, match: all.local[1], matches: all)
        await env.coordinator.addToMultiview(request)
        await settle()
        #expect(env.coordinator.multiview.tiles.count == 1)
        #expect(env.coordinator.multiview.tiles.first?.controller.request.queue.current.channel.name == "l2")
    }
}
