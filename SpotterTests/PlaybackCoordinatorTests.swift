import Foundation
import Playback
import SpotterModels
import SwiftUI
import Testing
@testable import Spotter

@MainActor
@Suite struct PlaybackCoordinatorTests {
    typealias F = PlaybackAppFixtures

    // MARK: Routing

    @Test func singleSuspendsMultiviewBeforeItsOwnLoad() async {
        let env = PlaybackEnv()
        env.ready()
        env.context(.multiview)
        await env.coordinator.addToMultiview(F.request("m1"))
        await settle()
        #expect(env.hub.engines.count == 1)
        await env.coordinator.play(F.request("s1"))
        await settle()
        let log = env.hub.log
        let tileStop = log.firstIndex(of: "e1:stop")
        let singleLoad = log.firstIndex { $0.hasPrefix("e2:load") }
        #expect(tileStop != nil && singleLoad != nil && tileStop! < singleLoad!)
        #expect(env.coordinator.singlePlayer != nil)
    }

    @Test func gatedActivationOfAThenBLeavesOnlyBAndStaleCloseCannotCloseB() async {
        let env = PlaybackEnv()
        env.ready()
        env.runtime.gateActivation()
        let a = F.request("a"), b = F.request("b")
        let first = Task { await env.coordinator.play(a) }
        await settle()
        let controllerA = env.coordinator.singlePlayer!
        let second = Task { await env.coordinator.play(b) }
        await settle()
        let controllerB = env.coordinator.singlePlayer!
        #expect(controllerA !== controllerB)
        env.runtime.openGate()
        await first.value
        await second.value
        await settle()
        #expect(env.hub.engines.map(\.loadedChannel) == [F.id("b").rawValue])
        env.coordinator.closeSingle(id: controllerA.id)
        #expect(env.coordinator.singlePlayer === controllerB)
        #expect(env.hub.liveCount == 1)
    }

    @Test func pendingLaunchIsDemandBeforeLoadAndCloseWithdrawsIt() async {
        let env = PlaybackEnv()
        env.ready()
        env.runtime.gateActivation()
        let launch = Task { await env.coordinator.play(F.request("a")) }
        await settle()
        #expect(env.runtime.demands.count == 1)
        #expect(env.hub.engines.isEmpty)
        env.coordinator.closeSingle(id: env.coordinator.singlePlayer!.id)
        #expect(env.runtime.clearCount == 1)
        env.runtime.openGate()
        await launch.value
        await settle()
        #expect(env.hub.engines.isEmpty)
    }

    @Test func singleToMultiviewHandoffNeverDropsDemandAndStopsSingleBeforeFirstTileLoad() async {
        let env = PlaybackEnv()
        env.ready()
        await env.coordinator.play(F.request("s1"))
        await settle()
        let single = env.coordinator.singlePlayer!
        let clearsBefore = env.runtime.clearCount
        await env.coordinator.addToMultiview(F.request("m1"), fromSingleID: single.id)
        await settle()
        #expect(env.runtime.clearCount == clearsBefore)
        #expect(env.coordinator.singlePlayer == nil)
        #expect(env.coordinator.multiview.tiles.count == 1)
        let log = env.hub.log
        let stop = log.firstIndex(of: "e1:stop")
        let load = log.firstIndex { $0.hasPrefix("e2:load") }
        #expect(stop != nil && load != nil && stop! < load!, "\(log)")
        #expect(env.hub.liveCount == 1)
        #expect(env.coordinator.multiviewNavigationID != nil)
    }

    @Test func fullSessionConfirmLeavesSinglePlayingUntilConfirmAndPortraitCapNeverStopsSingle() async {
        let env = PlaybackEnv()
        env.ready()
        env.context(.multiview, limit: 2)
        await env.coordinator.addToMultiview(F.request("m1"))
        await env.coordinator.addToMultiview(F.request("m2"))
        await settle()
        await env.coordinator.play(F.request("s1"))
        await settle()
        let single = env.coordinator.singlePlayer!
        let singleEngine = env.hub.engines.last!
        await env.coordinator.addToMultiview(F.request("m3"), fromSingleID: single.id)
        await settle()
        let addition = env.coordinator.pendingAddition
        #expect(addition != nil)
        #expect(env.coordinator.singlePlayer === single)
        #expect(singleEngine.stopCount == 0)
        #expect(env.coordinator.multiview.tiles.count == 2)
        let tileID = env.coordinator.multiview.tiles[1].id
        await env.coordinator.confirmReplacement(additionID: addition!.id, tileID: tileID)
        await settle()
        #expect(env.coordinator.singlePlayer == nil)
        #expect(singleEngine.stopCount == 1)
        #expect(env.coordinator.pendingAddition == nil)
        #expect(env.coordinator.multiview.tiles[1].controller.currentCandidate.channel.id == F.id("m3"))
        #expect(env.coordinator.multiview.audibleTileID == tileID)
        #expect(env.hub.liveCount <= 2)
    }

    @Test func secondPendingAddIsLatestWinsAndStaleConfirmAndCancelCannotAlterIt() async {
        let env = PlaybackEnv()
        env.ready()
        env.context(.multiview, limit: 2)
        await env.coordinator.addToMultiview(F.request("m1"))
        await env.coordinator.addToMultiview(F.request("m2"))
        await env.coordinator.addToMultiview(F.request("m3"))
        let first = env.coordinator.pendingAddition!
        await env.coordinator.addToMultiview(F.request("m4"))
        let second = env.coordinator.pendingAddition!
        #expect(first.id != second.id)
        env.coordinator.cancelAddition(id: first.id)
        #expect(env.coordinator.pendingAddition?.id == second.id)
        await env.coordinator.confirmReplacement(additionID: first.id, tileID: env.coordinator.multiview.tiles[0].id)
        #expect(env.coordinator.pendingAddition?.id == second.id)
        #expect(env.coordinator.multiview.tiles[0].controller.currentCandidate.channel.id == F.id("m1"))
    }

    @Test func healthyDuplicateSelectsExistingTileWithoutAllocating() async {
        let env = PlaybackEnv()
        env.ready()
        env.context(.multiview, limit: 2)
        await env.coordinator.addToMultiview(F.request("m1"))
        await env.coordinator.addToMultiview(F.request("m2"))
        await settle()
        let engines = env.hub.engines.count
        await env.coordinator.addToMultiview(F.request("m1"))
        await settle()
        #expect(env.coordinator.multiview.tiles.count == 2)
        #expect(env.hub.engines.count == engines)
        #expect(env.coordinator.pendingAddition == nil)
    }

    @Test func pausedDuplicateWithOriginatingSingleLeavesBothAlone() async {
        let env = PlaybackEnv()
        env.ready()
        env.context(.multiview, limit: 2)
        await env.coordinator.addToMultiview(F.request("m1"))
        await settle()
        env.coordinator.multiview.tiles[0].controller.pause()
        await env.coordinator.play(F.request("s1"))
        await settle()
        let single = env.coordinator.singlePlayer!
        let stops = env.hub.engines.map(\.stopCount)
        await env.coordinator.addToMultiview(F.request("m1"), fromSingleID: single.id)
        await settle()
        #expect(env.coordinator.singlePlayer === single)
        #expect(env.hub.engines.map(\.stopCount) == stops)
        #expect(env.coordinator.multiview.tiles[0].controller.wantsToPlay == false)
    }

    @Test func addBeforeFirstMultiviewVisitUsesDefaultTwoThenRootLandscapeAllowsFour() async {
        let env = PlaybackEnv()
        env.ready()  // Games tab, default limit 2
        await env.coordinator.addToMultiview(F.request("m1"))
        await env.coordinator.addToMultiview(F.request("m2"))
        #expect(env.coordinator.multiview.visibleLimit == 2)
        await env.coordinator.addToMultiview(F.request("m3"))
        #expect(env.coordinator.pendingAddition != nil)
        env.context(.games, limit: 4)  // root rotation measured while on Games
        #expect(env.coordinator.multiview.visibleLimit == 4)
        await env.coordinator.addToMultiview(F.request("m3"))
        #expect(env.coordinator.multiview.tiles.count == 3)
    }

    // MARK: Lifecycle

    @Test func inactiveDoesNotStopReloadOrCancelRecovery() async {
        let env = PlaybackEnv()
        env.ready()
        await env.coordinator.play(F.request("s1"))
        await settle()
        let calls = env.runtime.calls
        env.context(.games, .inactive)
        await settle()
        #expect(env.hub.engines.count == 1)
        #expect(env.hub.engines[0].stopCount == 0)
        #expect(env.runtime.calls == calls)
        env.context(.games, .active)
        await settle()
        #expect(env.hub.engines.count == 1)
    }

    @Test func backgroundSuspendsAndClearsDemandSynchronouslyBeforeAnyAsyncGateOpens() async {
        let env = PlaybackEnv()
        env.ready()
        env.context(.multiview)
        await env.coordinator.addToMultiview(F.request("m1"))
        await settle()
        let engine = env.hub.engines[0]
        // A pending activation behind a closed gate.
        env.runtime.gateActivation()
        env.context(.multiview, .inactive)
        env.coordinator.multiview.tiles[0].controller.pause()
        env.coordinator.multiview.tiles[0].controller.play()
        env.context(.multiview, .background)
        // No `await` between the call and these assertions.
        #expect(engine.stopCount >= 1)
        #expect(env.runtime.calls.last == "clear")
        env.runtime.openGate()
        await settle()
        #expect(env.hub.liveCount == 0)
        env.context(.multiview, .inactive)  // inactive cannot restore after background
        await settle()
        #expect(env.hub.liveCount == 0)
        env.context(.multiview, .active)
        await settle()
        #expect(env.hub.liveCount == 1)
    }

    @Test func backgroundedExternalVideoSingleKeepsItsEngine() async throws {
        let env = PlaybackEnv(singlePolicy: .pictureInPicture)
        env.ready()
        await env.coordinator.play(F.request("s1"))
        await settle()
        env.coordinator.start()
        let engine = try #require(env.hub.engines.last)
        engine.emit(.externalVideo(true))
        await settle()
        env.context(.games, .background)
        await settle()
        #expect(env.hub.liveCount == 1)
        #expect(engine.stopCount == 0)
    }

    @Test func backgroundedLocalSingleStillSuspends() async throws {
        let env = PlaybackEnv(singlePolicy: .pictureInPicture)
        env.ready()
        await env.coordinator.play(F.request("s1"))
        await settle()
        env.coordinator.start()
        env.context(.games, .background)
        await settle()
        #expect(env.hub.liveCount == 0)
    }

    @Test func externalVideoLostWhileBackgroundedSuspends() async throws {
        let env = PlaybackEnv(singlePolicy: .pictureInPicture)
        env.ready()
        await env.coordinator.play(F.request("s1"))
        await settle()
        env.coordinator.start()
        let engine = try #require(env.hub.engines.last)
        engine.emit(.externalVideo(true))
        await settle()
        env.context(.games, .background)
        await settle()
        #expect(env.hub.liveCount == 1)
        engine.emit(.externalVideo(false))
        await settle()
        #expect(env.hub.liveCount == 0)
    }

    @Test func otherTabStopsDriversKeepsAssignmentsAndRestoreRespectsPause() async {
        let env = PlaybackEnv()
        env.ready()
        env.context(.multiview)
        await env.coordinator.addToMultiview(F.request("m1"))
        await env.coordinator.addToMultiview(F.request("m2"))
        await settle()
        env.coordinator.multiview.tiles[1].controller.pause()
        env.context(.settings)
        await settle()
        #expect(env.hub.liveCount == 0)
        #expect(env.coordinator.multiview.tiles.count == 2)
        #expect(env.runtime.calls.last == "clear")
        env.context(.multiview)
        await settle()
        #expect(env.hub.liveCount == 1)  // the paused tile stays paused
    }

    @Test func interruptionSuspendsSynchronouslyAndResumeNeedsShouldResumeAndActive() async {
        let env = PlaybackEnv()
        env.ready()
        await env.coordinator.play(F.request("s1"))
        await settle()
        env.coordinator.start()
        env.runtime.send(.interruptionBegan)
        #expect(env.hub.liveCount == 0)
        #expect(env.runtime.calls.last == "clear")
        env.context(.games, .inactive)
        env.runtime.send(.interruptionEnded(shouldResume: true))
        await settle()
        #expect(env.hub.liveCount == 0)  // not active yet
        env.context(.games, .active)
        await settle()
        #expect(env.hub.liveCount == 1)
    }

    @Test func interruptionEndedWithoutResumeDoesNotAutoPlayOnLaterSceneChange() async {
        let env = PlaybackEnv()
        env.ready()
        await env.coordinator.play(F.request("s1"))
        await settle()
        env.coordinator.start()
        env.runtime.send(.interruptionBegan)
        env.runtime.send(.interruptionEnded(shouldResume: false))
        env.context(.games, .background)
        env.context(.games, .active)
        await settle()
        #expect(env.hub.liveCount == 0)
        #expect(env.coordinator.singlePlayer?.wantsToPlay == false)
    }

    @Test func privateRouteLossClearsIntent() async {
        let env = PlaybackEnv()
        env.ready()
        await env.coordinator.play(F.request("s1"))
        await settle()
        env.coordinator.start()
        env.runtime.send(.privateRouteLost)
        #expect(env.coordinator.singlePlayer?.wantsToPlay == false)
        #expect(env.runtime.calls.last == "clear")
    }

    @Test func genericRouteLossPausesButKeepsTheReceiverVideoIntent() async throws {
        let env = PlaybackEnv(singlePolicy: .pictureInPicture)
        env.ready()
        await env.coordinator.play(F.request("s1"))
        await settle()
        env.coordinator.start()
        let engine = try #require(env.hub.engines.last)
        engine.emit(.airPlay(PlaybackAirPlayState(pictureStaysLocal: true, pictureCanMoveToReceiver: true)))
        env.coordinator.singlePlayer?.showVideoOnReceiver()
        env.runtime.send(.privateRouteLost)
        #expect(engine.receiverVideoCalls == [true])
        #expect(env.coordinator.singlePlayer?.wantsToPlay == false)
    }

    @Test func receiverChangeWithdrawsTheReceiverVideoIntent() async throws {
        let env = PlaybackEnv(singlePolicy: .pictureInPicture)
        env.ready()
        await env.coordinator.play(F.request("s1"))
        await settle()
        env.coordinator.start()
        let engine = try #require(env.hub.engines.last)
        engine.emit(.airPlay(PlaybackAirPlayState(pictureStaysLocal: true, pictureCanMoveToReceiver: true)))
        env.coordinator.singlePlayer?.showVideoOnReceiver()
        env.runtime.send(.airPlayReceiverChanged)
        #expect(engine.receiverVideoCalls == [true, false])
        // A's confirmation, delivered late (queued KVO), must not re-arm consent for the receiver that replaced it.
        engine.emit(.externalVideo(true))
        #expect(engine.receiverVideoCalls == [true, false])
        // The next observed `externalVideo(false)` re-arms confirmation. It can come from a nil player binding and does not identify a receiver. Only then does B's confirmed external video count.
        engine.emit(.externalVideo(false))
        engine.emit(.airPlay(PlaybackAirPlayState(pictureStaysLocal: true, pictureCanMoveToReceiver: true)))
        engine.emit(.externalVideo(true))
        #expect(engine.receiverVideoCalls == [true, false, true])
    }

    @Test func demandIsNeverRaisedForIdleOrOffscreenMultiviewAndFinalZeroClearsOnce() async {
        let env = PlaybackEnv()
        env.ready()
        env.context(.multiview)
        await settle()
        #expect(env.runtime.calls.isEmpty)  // no tiles: idle
        await env.coordinator.addToMultiview(F.request("m1"))
        await settle()
        #expect(env.runtime.calls == ["demand"])
        env.context(.games)  // offscreen
        env.context(.games, .inactive)
        env.context(.games, .active)
        #expect(env.runtime.clearCount == 1)
        #expect(env.runtime.calls == ["demand", "clear"])
    }

    // MARK: Demo

    @Test func demoNeverCreatesProductionEngineOrActivatesAudio() async {
        let coordinator = PlaybackCoordinator.preview()
        coordinator.applyContext(selectedTab: .games, scenePhase: .active, visibleLimit: 2)
        await coordinator.play(F.request("demo"))
        await settle()
        let single = coordinator.singlePlayer
        #expect(single != nil)
        #expect(coordinator.multiview.tiles.isEmpty)
        #expect(single?.status == .playing)
    }
}

@MainActor
@Suite struct PlaybackCoordinatorReviewTests {
    typealias F = PlaybackAppFixtures

    @Test func fastActivationCannotStartSingleOrTileBeforeValidation() async {
        let env = PlaybackEnv(requiresValidation: true)
        env.ready()
        await env.coordinator.play(F.request("s1"))
        await settle()
        #expect(env.hub.engines.isEmpty)
        #expect(env.runtime.calls.isEmpty)  // not even demand before the lookup
        env.coordinator.reconcileChannels(F.lookup(["s1"]), completeSources: [F.sourceA])
        await settle()
        #expect(env.hub.engines.count == 1)

        env.coordinator.closeSingle(id: env.coordinator.singlePlayer!.id)
        env.context(.multiview)
        let callsBefore = env.runtime.calls
        let add = Task { await env.coordinator.addToMultiview(F.request("m1")) }
        await settle()
        #expect(env.hub.engines.count == 1)
        #expect(env.coordinator.requestedChannelIDs.contains(F.id("m1")))
        #expect(env.runtime.calls == callsBefore)  // an unvalidated reservation holds no audio demand
        env.coordinator.reconcileChannels(F.lookup(["m1"]), completeSources: [F.sourceA])
        await add.value
        await settle()
        #expect(env.hub.engines.count == 2)
    }

    @Test func pausedTilePlayWaitsForActivationBeforeTouchingEngine() async {
        let env = PlaybackEnv()
        env.ready()
        env.context(.multiview)
        await env.coordinator.addToMultiview(F.request("m1"))
        await settle()
        let controller = env.coordinator.multiview.tiles[0].controller
        controller.pause()
        await settle()
        #expect(env.runtime.calls.last == "clear")
        env.runtime.gateActivation()
        let loads = env.hub.engines.count
        controller.play()
        // Audio is not active: no new engine, and nothing loaded yet.
        #expect(env.hub.engines.count == loads)
        #expect(env.hub.liveCount == 0)
        await settle()
        #expect(env.hub.liveCount == 0)
        env.runtime.openGate()
        await settle()
        #expect(env.hub.liveCount == 1)
    }

    @Test func cancelOrSupersessionDuringAudioWaitCannotReplaceTileOrStopSingle() async {
        let env = PlaybackEnv()
        env.ready()
        env.context(.multiview, limit: 2)
        await env.coordinator.addToMultiview(F.request("m1"))
        await env.coordinator.addToMultiview(F.request("m2"))
        await settle()
        await env.coordinator.play(F.request("s1"))
        await settle()
        let single = env.coordinator.singlePlayer!
        let singleEngine = env.hub.engines.last!
        await env.coordinator.addToMultiview(F.request("m3"), fromSingleID: single.id)
        let addition = env.coordinator.pendingAddition!
        let tileID = env.coordinator.multiview.tiles[1].id

        // Cancel while the audio wait is open.
        env.runtime.gateActivation()
        env.coordinator.restrictSources(to: [F.sourceA, F.sourceB])
        env.context(.games, .background)
        env.context(.games, .active)
        let confirm = Task { await env.coordinator.confirmReplacement(additionID: addition.id, tileID: tileID) }
        await settle()
        env.coordinator.cancelAddition(id: addition.id)
        env.runtime.openGate()
        await confirm.value
        await settle()
        #expect(env.coordinator.multiview.tiles[1].controller.currentCandidate.channel.id == F.id("m2"))
        #expect(env.coordinator.singlePlayer === single)

        // Supersession.
        await env.coordinator.addToMultiview(F.request("m4"), fromSingleID: single.id)
        let first = env.coordinator.pendingAddition!
        env.runtime.gateActivation()
        env.context(.games, .background)
        env.context(.games, .active)
        let second = Task { await env.coordinator.confirmReplacement(additionID: first.id, tileID: tileID) }
        await settle()
        await env.coordinator.addToMultiview(F.request("m5"), fromSingleID: single.id)
        env.runtime.openGate()
        await second.value
        await settle()
        #expect(env.coordinator.multiview.tiles[1].controller.currentCandidate.channel.id == F.id("m2"))
        #expect(env.coordinator.singlePlayer === single)
        _ = singleEngine
    }

    @Test func persistentActivationFailureMakesExactlyOneAttemptUntilNewTrigger() async {
        let env = PlaybackEnv()
        env.ready()
        env.runtime.failure = PlaybackProblem.audioSession
        await env.coordinator.play(F.request("s1"))
        await settle(200)
        #expect(env.runtime.demands.count == 1)
        #expect(env.coordinator.problem == .audioSession)
        #expect(env.hub.engines.isEmpty)
        env.coordinator.retryAudio()
        await settle(200)
        #expect(env.runtime.demands.count == 2)
    }

    @Test func audioSessionFailureMessageIsVisibleToPlayerAndMultiviewAndClearsOnRecovery() async {
        let env = PlaybackEnv()
        env.ready()
        #expect(env.coordinator.audioSessionMessage == nil)
        env.runtime.failure = PlaybackProblem.audioSession
        await env.coordinator.play(F.request("s1"))
        await settle(200)
        // Both the player overlay and Multiview read this one fixed message.
        #expect(env.coordinator.audioSessionMessage == "Audio couldn't be started. Try again.")
        env.runtime.failure = nil
        env.coordinator.retryAudio()
        await settle(200)
        #expect(env.coordinator.audioSessionMessage == nil)
    }

    @Test func audioSessionFailureMessageShowsForMultiviewAddition() async {
        let env = PlaybackEnv()
        env.ready()
        env.context(.multiview, limit: 2)
        env.runtime.failure = PlaybackProblem.audioSession
        await env.coordinator.addToMultiview(F.request("m1"))
        await settle(200)
        #expect(env.coordinator.audioSessionMessage == PlaybackProblem.audioSession.message)
    }

    @Test func replaceStopsTargetThenSingleThenAdds() async {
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
        let addition = env.coordinator.pendingAddition!
        let tile = env.coordinator.multiview.tiles[1]
        await env.coordinator.confirmReplacement(additionID: addition.id, tileID: tile.id)
        await settle()
        let log = env.hub.log
        // e1,e2 = tiles, e3 = single. Target tile engine (e2) stops before the single (e3), both before the new load.
        let targetStop = log.firstIndex(of: "e2:stop")
        let singleStop = log.firstIndex(of: "e3:stop")
        let newLoad = log.lastIndex { $0.contains(":load=") }
        #expect(targetStop != nil && singleStop != nil && newLoad != nil, "\(log)")
        #expect(targetStop! < singleStop! && singleStop! < newLoad!, "\(log)")
    }

    @Test func laterCompleteSnapshotOmittingAChannelDeauthorizesIt() async {
        let env = PlaybackEnv(requiresValidation: true)
        env.ready()
        env.coordinator.reconcileChannels(F.lookup(["s1"]), completeSources: [F.sourceA])
        env.coordinator.reconcileChannels(F.lookup(["x"]), completeSources: [F.sourceA])
        await env.coordinator.play(F.request("s1"))
        await settle()
        #expect(env.hub.engines.isEmpty)
        #expect(env.runtime.calls.isEmpty)
    }

    @Test func transferOmittedFromCompleteSnapshotIsRejectedAndReleasesDemand() async {
        let env = PlaybackEnv(requiresValidation: true)
        env.ready()
        env.context(.multiview)
        let add = Task { await env.coordinator.addToMultiview(F.request("m1")) }
        await settle()
        #expect(env.coordinator.requestedChannelIDs.contains(F.id("m1")))
        env.coordinator.reconcileChannels(F.lookup(["other"]), completeSources: [F.sourceA])
        await add.value
        await settle()
        #expect(env.coordinator.multiview.tiles.isEmpty)
        #expect(env.coordinator.problem == .sourceUnavailable)
        #expect(env.runtime.calls.isEmpty)
        #expect(!env.coordinator.requestedChannelIDs.contains(F.id("m1")))
    }

    @Test func omissionEvidenceSurvivesALaterNonCompleteSnapshot() async {
        let env = PlaybackEnv(requiresValidation: true)
        env.ready()
        env.context(.multiview)
        let add = Task { await env.coordinator.addToMultiview(F.request("m1")) }
        await settle()
        // Both snapshots land synchronously, before the waiter can run.
        env.coordinator.reconcileChannels(F.lookup(["other"]), completeSources: [F.sourceA])
        env.coordinator.reconcileChannels([:], completeSources: [])
        await add.value
        await settle()
        #expect(env.coordinator.problem == .sourceUnavailable)
        #expect(env.coordinator.multiview.tiles.isEmpty)
        #expect(env.runtime.calls.isEmpty)
        #expect(!env.coordinator.requestedChannelIDs.contains(F.id("m1")))
    }
}
