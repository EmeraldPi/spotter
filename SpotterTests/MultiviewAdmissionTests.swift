import Foundation
import Playback
import Testing
@testable import Spotter

@MainActor @Suite struct MultiviewAdmissionTests {
    typealias F = PlaybackAppFixtures

    /// Two visible tiles at limit 2 plus a playing single that wants to add a third.
    private func fullWithSingle() async -> (env: PlaybackEnv, single: PlaybackController, addition: MultiviewAddition) {
        let env = PlaybackEnv()
        env.ready()
        env.context(.multiview, limit: 2)
        await env.coordinator.addToMultiview(F.request("m1"))
        await env.coordinator.addToMultiview(F.request("m2"))
        await settle()
        await env.coordinator.play(F.request("s1"))
        await settle()
        let single = env.coordinator.singlePlayer!
        await env.coordinator.addToMultiview(F.request("m3"), fromSingleID: single.id)
        await settle()
        return (env, single, env.coordinator.pendingAddition!)
    }

    @Test func cancelLeavesSingleAndSessionUnchanged() async {
        let (env, single, addition) = await fullWithSingle()
        let before = env.hub.log
        env.coordinator.cancelAddition(id: addition.id)
        await settle()
        #expect(env.coordinator.pendingAddition == nil)
        #expect(env.coordinator.singlePlayer === single)
        #expect(env.coordinator.multiview.tiles.count == 2)
        #expect(env.hub.log == before)
    }

    @Test func confirmStopsTargetThenSingleBeforeIncomingLoadAndSparesTheOtherPeer() async {
        let (env, _, addition) = await fullWithSingle()
        let peer = env.coordinator.multiview.tiles[0]
        let target = env.coordinator.multiview.tiles[1]
        let before = env.hub.log.count
        await env.coordinator.confirmReplacement(additionID: addition.id, tileID: target.id)
        await settle()
        let log = Array(env.hub.log.dropFirst(before))
        // While the single plays, tile engines are already released, so only the single's stop is observable.
        let singleStop = log.firstIndex(of: "e3:stop")
        let load = log.firstIndex { $0.contains(":load=") }
        #expect(singleStop != nil && load != nil, "\(log)")
        #expect(singleStop! < load!, "\(log)")
        #expect(!log.contains("e1:stop"), "\(log)")  // the unrelated peer never restarts
        #expect(env.coordinator.multiview.tile(id: peer.id)?.controller.currentCandidate.channel.id == F.id("m1"))
        #expect(env.coordinator.singlePlayer == nil)
        #expect(env.coordinator.pendingAddition == nil)
    }

    @Test func staleAdditionAndRemovedTileAreIgnored() async {
        let (env, single, addition) = await fullWithSingle()
        await env.coordinator.confirmReplacement(additionID: UUID(), tileID: env.coordinator.multiview.tiles[0].id)
        await env.coordinator.confirmReplacement(additionID: addition.id, tileID: UUID())
        #expect(env.coordinator.pendingAddition?.id == addition.id)
        #expect(env.coordinator.singlePlayer === single)
        #expect(env.coordinator.multiview.tiles.map { $0.controller.currentCandidate.channel.id } == [F.id("m1"), F.id("m2")])
    }

    @Test func sourceDeletionRefusesTheSelection() async {
        let (env, single, addition) = await fullWithSingle()
        env.coordinator.restrictSources(to: [F.sourceB])  // the incoming channel's source is gone
        #expect(env.coordinator.pendingAddition == nil)
        await env.coordinator.confirmReplacement(additionID: addition.id, tileID: env.coordinator.multiview.tiles[0].id)
        #expect(env.coordinator.multiview.tiles.count == 2)
        _ = single
    }

    @Test func portraitReplacementMustTargetAVisibleTileAndHiddenAssignmentsAreRetained() async {
        let env = PlaybackEnv()
        env.ready()
        env.context(.multiview, limit: 4)
        for key in ["m1", "m2", "m3", "m4"] { await env.coordinator.addToMultiview(F.request(key)) }
        await settle()
        env.context(.multiview, limit: 2)  // rotate to portrait
        await settle()
        let session = env.coordinator.multiview
        let visible = session.visibleTileIDs
        let hidden = session.tiles.first { !visible.contains($0.id) }!
        await env.coordinator.addToMultiview(F.request("m5"))
        let addition = env.coordinator.pendingAddition!
        await env.coordinator.confirmReplacement(additionID: addition.id, tileID: hidden.id)
        #expect(env.coordinator.pendingAddition?.id == addition.id)  // refused: hidden target
        #expect(session.tiles.count == 4)
        let target = visible[1]
        await env.coordinator.confirmReplacement(additionID: addition.id, tileID: target)
        await settle()
        #expect(session.tiles.count == 4)  // nothing evicted implicitly
        #expect(session.tile(id: hidden.id) != nil)
        #expect(session.visibleTileIDs.contains(target))
        #expect(session.tile(id: target)?.controller.currentCandidate.channel.id == F.id("m5"))
    }

    @Test func rotationThatRestoresCapacityAddsInsteadOfReplacing() async {
        let env = PlaybackEnv()
        env.ready()
        env.context(.multiview, limit: 2)
        await env.coordinator.addToMultiview(F.request("m1"))
        await env.coordinator.addToMultiview(F.request("m2"))
        await env.coordinator.addToMultiview(F.request("m3"))
        let addition = env.coordinator.pendingAddition!
        env.context(.multiview, limit: 4)
        await settle()
        await env.coordinator.confirmReplacement(additionID: addition.id, tileID: env.coordinator.multiview.tiles[0].id)
        await settle()
        let ids = env.coordinator.multiview.tiles.map { $0.controller.currentCandidate.channel.id }
        #expect(ids == [F.id("m1"), F.id("m2"), F.id("m3")])
        #expect(env.coordinator.pendingAddition == nil)
    }

    @Test func duplicateConfirmSelectsExistingWithoutNewAssignment() async {
        let env = PlaybackEnv()
        env.ready()
        env.context(.multiview, limit: 2)
        await env.coordinator.addToMultiview(F.request("m1"))
        await env.coordinator.addToMultiview(F.request("m2"))
        await env.coordinator.addToMultiview(F.request("m3"))
        let addition = env.coordinator.pendingAddition!
        // Meanwhile m3 arrives on its own through another route (a tile swap), so the pending add is a duplicate.
        _ = await env.coordinator.replace(tileID: env.coordinator.multiview.tiles[0].id, with: F.request("m3"))
        let engines = env.hub.engines.count
        await env.coordinator.confirmReplacement(additionID: addition.id, tileID: env.coordinator.multiview.tiles[1].id)
        await settle()
        #expect(env.coordinator.multiview.tiles.count == 2)
        #expect(env.coordinator.multiview.tiles[1].controller.currentCandidate.channel.id == F.id("m2"))
        #expect(env.hub.engines.count == engines)
    }

    @Test func swapReplacementKeepsTileIDOrderAndAudioAndRefusesOccupiedChannels() async {
        let env = PlaybackEnv()
        env.ready()
        env.context(.multiview, limit: 2)
        await env.coordinator.addToMultiview(F.request("m1"))
        await env.coordinator.addToMultiview(F.request("m2"))
        await settle()
        let session = env.coordinator.multiview
        let first = session.tiles[0].id, second = session.tiles[1].id
        let audible = session.audibleTileID
        #expect(await env.coordinator.replace(tileID: first, with: F.request("m2")) == false)
        #expect(await env.coordinator.replace(tileID: first, with: F.request("m9")))
        await settle()
        #expect(session.tiles.map(\.id) == [first, second])
        #expect(session.audibleTileID == audible)
        #expect(session.tiles[0].controller.currentCandidate.channel.id == F.id("m9"))
    }
}
