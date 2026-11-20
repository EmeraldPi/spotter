import Foundation
import SpotterModels
import Testing

@testable import Playback

@MainActor
struct PlaybackReconciliationTests {
    private let source = PlaybackFixtures.sourceID

    private func request(_ keys: [String]) -> PlaybackRequest {
        let queue = PlaybackQueue(candidates: keys.map(PlaybackFixtures.candidate), selected: PlaybackFixtures.id(keys[0]))!
        return PlaybackRequest(game: nil, kind: .name, queue: queue)
    }

    private func lookup(_ keys: [String]) -> [ChannelID: Channel] {
        Dictionary(uniqueKeysWithValues: keys.map { (PlaybackFixtures.id($0), PlaybackFixtures.channel($0)) })
    }

    @Test func queueReplacesSameIDURLWithoutReorderingOrMovingCursor() throws {
        var queue = request(["a", "b", "c"]).queue
        let updatedURL = URL(string: "https://new.example.invalid/b")!
        var changed = PlaybackFixtures.channel("b")
        changed = Channel(
            id: changed.id, sourceID: changed.sourceID, name: changed.name, normalizedName: changed.normalizedName,
            streamURL: updatedURL)
        var snapshot = lookup(["a", "b", "c"])
        snapshot[changed.id] = changed
        let available = queue.reconcile(channelsByID: snapshot, enabledSources: [source], completeSources: [source])
        #expect(available)
        #expect(queue.current.channel.id == PlaybackFixtures.id("a"))
        let next = try #require(queue.next())
        #expect(next.channel.id == PlaybackFixtures.id("b"))
        #expect(next.channel.streamURL == updatedURL)
        #expect(queue.remainingCandidates.map(\.id) == ["a", "b", "c"].map(PlaybackFixtures.id))
    }

    @Test func queuePrunesRemovedSuccessorsPermanentlyAndKeepsUnknownSourcesUnvalidated() {
        var queue = request(["a", "b", "c"]).queue
        // "b" is missing from a complete snapshot: pruned for good.
        queue.reconcile(channelsByID: lookup(["a", "c"]), enabledSources: [source], completeSources: [source])
        #expect(queue.remainingCandidates.map(\.id) == ["a", "c"].map(PlaybackFixtures.id))
        // A later snapshot that lists "b" again does not bring it back.
        queue.reconcile(channelsByID: lookup(["a", "b", "c"]), enabledSources: [source], completeSources: [source])
        #expect(queue.remainingCandidates.map(\.id) == ["a", "c"].map(PlaybackFixtures.id))
        // Unknown source: candidates stay but are not loadable (not found in a validated snapshot).
        var unknown = request(["a", "b"]).queue
        unknown.reconcile(channelsByID: [:], enabledSources: [source], completeSources: [])
        #expect(unknown.remainingCandidates.count == 2)
        #expect(unknown.next() == nil)
    }

    @Test func disabledSourceRemovesEverythingButKeepsCurrentSnapshot() {
        var queue = request(["a", "b"]).queue
        let available = queue.reconcile(channelsByID: lookup(["a", "b"]), enabledSources: [], completeSources: [source])
        #expect(!available)
        #expect(queue.current.channel.id == PlaybackFixtures.id("a"))
        #expect(queue.remainingCandidates.count == 1)
    }

    @Test func channelRemovedDuringInFlightLoadCancelsStopsOnceAndDropsLateSuccess() async throws {
        let factory = FakeEngineFactory()
        factory.behavior = .gated
        let controller = PlaybackController(request: request(["a", "b"]), engineFactory: factory.make)
        controller.start(role: .primary)
        await settle()
        let engine = try #require(factory.engines.first)
        controller.reconcile(channelsByID: lookup(["b"]), enabledSources: [source], completeSources: [source])
        #expect(engine.stopCount == 1)
        #expect(controller.problem == .sourceUnavailable)
        #expect(controller.isTerminal)
        #expect(!controller.canStartCurrentCandidate)
        engine.releaseGate()
        await settle()
        #expect(engine.stopCount == 1)
        #expect(controller.problem == .sourceUnavailable)
        #expect(controller.status == .failed)
        #expect(controller.currentCandidate.channel.id == PlaybackFixtures.id("a"))  // display snapshot retained
    }

    @Test func unavailableCurrentCannotRetryOrPlayButExplicitNextUsesValidSuccessor() async throws {
        let factory = FakeEngineFactory()
        let controller = PlaybackController(request: request(["a", "b"]), engineFactory: factory.make)
        controller.start(role: .primary)
        await settle()
        controller.reconcile(channelsByID: lookup(["b"]), enabledSources: [source], completeSources: [source])
        let loads = factory.engines.count
        controller.retry()
        controller.play()
        await settle()
        #expect(factory.engines.count == loads)
        #expect(controller.tryNextStream())
        await settle()
        #expect(controller.currentCandidate.channel.id == PlaybackFixtures.id("b"))
        #expect(controller.canStartCurrentCandidate)
        #expect(factory.engines.count == loads + 1)
    }

    @Test func healthyStreamSurvivesUnknownSourceSnapshot() async {
        let factory = FakeEngineFactory()
        let controller = PlaybackController(request: request(["a", "b"]), engineFactory: factory.make)
        controller.start(role: .primary)
        await settle()
        controller.reconcile(channelsByID: [:], enabledSources: [source], completeSources: [])
        #expect(controller.canStartCurrentCandidate)
        #expect(controller.problem == nil)
        #expect(factory.engines[0].stopCount == 0)
        #expect(!controller.hasNextStream)  // the successor is not validated
        #expect(controller.requestedChannelIDs == Set(["a", "b"].map(PlaybackFixtures.id)))
    }
}
