import Testing
import SpotterModels
@testable import Playback

private func keys(_ candidates: [PlaybackCandidate]) -> [String] {
    candidates.map { $0.channel.name }
}

@Suite struct PlaybackQueueTests {
    @Test func duplicatesKeepFirstOccurrence() throws {
        let queue = try #require(
            PlaybackQueue(
                candidates: ["a", "b", "a", "c", "b"].map(PlaybackFixtures.candidate), selected: PlaybackFixtures.id("a")))
        #expect(keys(queue.remainingCandidates) == ["a", "b", "c"])
    }

    @Test func preselectedPrefixIsDropped() throws {
        let queue = try #require(
            PlaybackQueue(
                candidates: ["a", "b", "c", "d"].map(PlaybackFixtures.candidate), selected: PlaybackFixtures.id("c")))
        #expect(queue.current.channel.name == "c")
        #expect(keys(queue.remainingCandidates) == ["c", "d"])
    }

    @Test func loadableRemainingExcludesCandidatesRetainedFromIncompleteSources() throws {
        var queue = try #require(
            PlaybackQueue(
                candidates: ["a", "b", "c"].map(PlaybackFixtures.candidate), selected: PlaybackFixtures.id("a")))
        let source = queue.current.channel.sourceID
        // The snapshot lacks "b" but is not complete: "b" is retained, yet not validated.
        queue.reconcile(
            channelsByID: [PlaybackFixtures.id("a"): queue.current.channel,
                           PlaybackFixtures.id("c"): PlaybackFixtures.candidate("c").channel],
            enabledSources: [source], completeSources: [])
        #expect(keys(queue.remainingCandidates) == ["a", "b", "c"])
        #expect(keys(queue.loadableRemainingCandidates) == ["a", "c"])
    }

    @Test func emptyOrAbsentSelectionFails() {
        #expect(PlaybackQueue(candidates: [], selected: PlaybackFixtures.id("a")) == nil)
        #expect(PlaybackQueue(candidates: [PlaybackFixtures.candidate("a")], selected: PlaybackFixtures.id("z")) == nil)
    }

    @Test func excludedNextIsSkipped() throws {
        var queue = try #require(
            PlaybackQueue(
                candidates: ["a", "b", "c"].map(PlaybackFixtures.candidate), selected: PlaybackFixtures.id("a")))
        let excluded: Set<ChannelID> = [PlaybackFixtures.id("b")]
        #expect(queue.next(excluding: excluded)?.channel.name == "c")
        let moved = queue.advance(excluding: excluded)
        #expect(moved)
        #expect(queue.current.channel.name == "c")
    }

    @Test func allRemainingExcludedLeavesCurrentUnchanged() throws {
        var queue = try #require(
            PlaybackQueue(
                candidates: ["a", "b", "c"].map(PlaybackFixtures.candidate), selected: PlaybackFixtures.id("a")))
        let excluded: Set<ChannelID> = [PlaybackFixtures.id("b"), PlaybackFixtures.id("c")]
        #expect(queue.next(excluding: excluded) == nil)
        let moved = queue.advance(excluding: excluded)
        #expect(!moved)
        #expect(queue.current.channel.name == "a")
        #expect(keys(queue.remainingCandidates) == ["a", "b", "c"])
    }

    @Test func advanceExhaustsWithoutWrapping() throws {
        var queue = try #require(
            PlaybackQueue(candidates: ["a", "b"].map(PlaybackFixtures.candidate), selected: PlaybackFixtures.id("a")))
        let first = queue.advance()
        let second = queue.advance()
        #expect(first)
        #expect(!second)
        #expect(queue.current.channel.name == "b")
        #expect(queue.next() == nil)
    }
}
