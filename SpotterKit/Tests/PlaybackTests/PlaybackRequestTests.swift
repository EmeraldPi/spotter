import Testing
import SpotterModels
@testable import Playback

private func matches(
    national: [String] = [], local: [String] = [], guide: [String] = [], name: [String] = []
) -> GameMatches {
    GameMatches(
        gameID: "1",
        national: national.map { PlaybackFixtures.match($0, kind: .broadcast) },
        local: local.map { PlaybackFixtures.match($0, kind: .broadcast) },
        guide: guide.map { PlaybackFixtures.match($0, kind: .guide) },
        name: name.map { PlaybackFixtures.match($0, kind: .name) })
}

@Suite struct PlaybackRequestTests {
    @Test func watchUsesFirstNonEmptyKind() throws {
        let broadcast = try #require(
            PlaybackRequest.watch(
                game: PlaybackFixtures.game(), matches: matches(national: ["n"], local: ["l"], guide: ["g"], name: ["x"])))
        #expect(broadcast.kind == .broadcast)
        #expect(broadcast.queue.current.channel.name == "n")
        #expect(broadcast.queue.remainingCandidates.map(\.channel.name) == ["n", "l"])

        let guide = try #require(
            PlaybackRequest.watch(game: PlaybackFixtures.game(), matches: matches(guide: ["g"], name: ["x"])))
        #expect(guide.kind == .guide)
        #expect(guide.queue.current.channel.name == "g")

        let name = try #require(PlaybackRequest.watch(game: PlaybackFixtures.game(), matches: matches(name: ["x"])))
        #expect(name.kind == .name)
        #expect(name.game?.id == "1")
    }

    @Test func rowStartsAtTappedChannel() throws {
        let all = matches(guide: ["g1", "g2", "g3"])
        let request = PlaybackRequest.selected(game: PlaybackFixtures.game(), match: all.guide[1], matches: all)
        #expect(request.kind == .guide)
        #expect(request.queue.current.channel.name == "g2")
        #expect(request.queue.remainingCandidates.map(\.channel.name) == ["g2", "g3"])
    }

    @Test func nextNeverWrapsOrCrossesKinds() throws {
        let all = matches(national: ["n"], guide: ["g"])
        var request = try #require(PlaybackRequest.watch(game: PlaybackFixtures.game(), matches: all))
        #expect(request.queue.next() == nil)
        let moved = request.queue.advance()
        #expect(!moved)
        #expect(request.queue.current.channel.name == "n")
    }

    @Test func missingTappedMatchStillStartsIt() {
        let all = matches(guide: ["g1", "g2"])
        let vanished = PlaybackFixtures.match("gone", kind: .guide)
        let request = PlaybackRequest.selected(game: PlaybackFixtures.game(), match: vanished, matches: all)
        #expect(request.queue.current.channel.name == "gone")
        #expect(request.queue.remainingCandidates.map(\.channel.name) == ["gone", "g1", "g2"])
    }

    @Test func emptyWatchReturnsNil() {
        #expect(PlaybackRequest.watch(game: PlaybackFixtures.game(), matches: matches()) == nil)
    }

    @Test func requestsGetFreshIDs() throws {
        let queue = try #require(
            PlaybackQueue(candidates: [PlaybackFixtures.candidate("a")], selected: PlaybackFixtures.id("a")))
        let a = PlaybackRequest(game: nil, kind: .name, queue: queue)
        let b = PlaybackRequest(game: nil, kind: .name, queue: queue)
        #expect(a.id != b.id)
    }
}
