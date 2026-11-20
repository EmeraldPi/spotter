import Foundation
import Playback
import SpotterModels
import Testing
@testable import Spotter

@MainActor
@Suite struct AppPlaybackReconciliationTests {
    typealias F = PlaybackAppFixtures

    @Test func disabledSourceStopsSingleSynchronouslyBeforeGatedContentAndNeverResurrects() async {
        let env = PlaybackEnv()
        env.ready()
        await env.coordinator.play(F.request("s1", "s2"))
        await settle()
        let single = env.coordinator.singlePlayer!
        env.coordinator.restrictSources(to: [F.sourceB])  // no await before the assertions
        #expect(env.hub.liveCount == 0)
        #expect(single.problem == .sourceUnavailable)
        #expect(env.runtime.calls.last == "clear")
        env.coordinator.restrictSources(to: [F.sourceA, F.sourceB])
        await settle()
        #expect(env.hub.liveCount == 0)
        single.retry()
        await settle()
        #expect(env.hub.engines.count == 1)
    }

    @Test func disabledSourceStopsTileAndGuardsRetry() async {
        let env = PlaybackEnv()
        env.ready()
        env.context(.multiview)
        await env.coordinator.addToMultiview(F.request("m1"))
        await settle()
        env.coordinator.restrictSources(to: [F.sourceB])
        #expect(env.hub.liveCount == 0)
        env.coordinator.restrictSources(to: [F.sourceA, F.sourceB])
        await settle()
        #expect(env.hub.liveCount == 0)
        let tile = env.coordinator.multiview.tiles[0]
        env.coordinator.multiview.retry(tileID: tile.id)
        await settle()
        #expect(env.hub.liveCount == 0)
    }

    @Test func removedCurrentWithExplicitNextUsesValidSuccessorAndPrunesRemovedOnes() async {
        let env = PlaybackEnv()
        env.ready()
        await env.coordinator.play(F.request("a", "b", "c"))
        await settle()
        let single = env.coordinator.singlePlayer!
        env.coordinator.reconcileChannels(F.lookup(["c"]), completeSources: [F.sourceA])
        #expect(single.problem == .sourceUnavailable)
        #expect(env.hub.liveCount == 0)
        #expect(single.requestedChannelIDs == [F.id("a"), F.id("c")])  // "b" permanently pruned
        #expect(single.tryNextStream())
        await settle()
        #expect(single.currentCandidate.channel.id == F.id("c"))
        #expect(env.hub.liveCount == 1)
        #expect(!single.hasNextStream)  // no cross-list fallback
    }

    @Test func omittedFailedOrEmptySourceSnapshotsPreserveHealthyPlayback() async {
        let env = PlaybackEnv()
        env.ready()
        await env.coordinator.play(F.request("a", "b"))
        await settle()
        let single = env.coordinator.singlePlayer!
        env.coordinator.reconcileChannels([:], completeSources: [])
        await settle()
        #expect(single.problem == nil)
        #expect(env.hub.liveCount == 1)
        #expect(!single.hasNextStream)  // the new candidate is not found in a validated snapshot
        env.coordinator.reconcileChannels(F.lookup(["a", "b"]), completeSources: [F.sourceA])
        #expect(single.hasNextStream)
    }

    @Test func sameIDURLUpdateReachesTheNextLoadWithoutReordering() async {
        let env = PlaybackEnv()
        env.ready()
        await env.coordinator.play(F.request("a", "b"))
        await settle()
        var lookup = F.lookup(["a", "b"])
        lookup[F.id("b")] = F.channel("b", url: "https://moved.example.invalid/b")
        env.coordinator.reconcileChannels(lookup, completeSources: [F.sourceA])
        let single = env.coordinator.singlePlayer!
        #expect(single.requestedChannelIDs == [F.id("a"), F.id("b")])
        #expect(single.request.queue.next()?.channel.streamURL.host == "moved.example.invalid")
    }

    @Test func requestedIDsAggregateSingleAndTiles() async {
        let env = PlaybackEnv()
        env.ready()
        env.context(.multiview)
        await env.coordinator.addToMultiview(F.request("m1", "m2"))
        await env.coordinator.play(F.request("s1"))
        #expect(env.coordinator.requestedChannelIDs == [F.id("m1"), F.id("m2"), F.id("s1")])
    }

    @Test func requestWithDisabledSourceStartsNoEngine() async {
        let env = PlaybackEnv()
        env.ready()
        env.coordinator.restrictSources(to: [F.sourceB])
        await env.coordinator.play(F.request("a"))
        await settle()
        #expect(env.coordinator.singlePlayer == nil)
        #expect(env.coordinator.problem == .sourceUnavailable)
        #expect(env.hub.engines.isEmpty)
    }
}
