import Foundation
import Playback
import SpotterModels
import SwiftUI
import Testing
@testable import Spotter

/// Every transport route that does not start in Spotter's own button ends in `PlaybackCoordinator.handleRemote`.
@MainActor
@Suite struct PlayerTransportRouteTests {
    typealias F = PlaybackAppFixtures

    private struct Rig {
        let env: PlaybackEnv
        let single: PlaybackController
        let engine: FakePlaybackEngine
    }

    private func playing(policy: PlaybackSessionPolicy = .pictureInPicture, pip: Bool = true) async -> Rig {
        let env = PlaybackEnv(singlePolicy: policy, clock: ManualPlaybackClock())
        env.ready()
        await env.coordinator.play(F.request("s1"))
        await settle()
        let single = env.coordinator.singlePlayer!
        let engine = env.hub.engines[0]
        engine.emit(.status(.playing))
        if pip { env.coordinator.setPictureInPictureActive(singleID: single.id, active: true) }
        return Rig(env: env, single: single, engine: engine)
    }

    // MARK: Lock screen and Control Center

    @Test func lockScreenPauseRoutesThroughCoordinatorIntent() async {
        let rig = await playing()
        rig.engine.emit(.remoteCommand(.pause))
        await settle()
        #expect(!rig.single.wantsToPlay)
        #expect(rig.engine.pauseCount == 1)
        #expect(rig.env.runtime.calls.last == "clear")
    }

    @Test func toggleUsesCurrentIntent() async {
        let rig = await playing()
        rig.engine.emit(.remoteCommand(.togglePlayPause))
        await settle()
        #expect(!rig.single.wantsToPlay)
        rig.engine.emit(.remoteCommand(.togglePlayPause))
        await settle()
        #expect(rig.single.wantsToPlay)
    }

    @Test func playThenPauseInArrivalOrderEndsPaused() async {
        let rig = await playing()
        rig.single.pause()
        rig.env.coordinator.handleRemote(singleID: rig.single.id, command: .pause)
        await settle()
        let playsBefore = rig.engine.playCount
        // Both commands arrive back to back, with no suspension point between them.
        rig.env.coordinator.handleRemote(singleID: rig.single.id, command: .play)
        rig.env.coordinator.handleRemote(singleID: rig.single.id, command: .pause)
        await settle()
        #expect(!rig.single.wantsToPlay)  // the newer Pause wins
        #expect(rig.engine.playCount == playsBefore)  // a stale Play never reaches the engine
        #expect(rig.engine.log.last != "play")
    }

    @Test func pauseThenPlayInArrivalOrderEndsPlaying() async {
        let rig = await playing()
        rig.env.coordinator.handleRemote(singleID: rig.single.id, command: .pause)
        rig.env.coordinator.handleRemote(singleID: rig.single.id, command: .play)
        await settle()
        #expect(rig.single.wantsToPlay)
    }

    @Test func requestPlayingRecordsIntentSynchronously() async {
        let rig = await playing()
        rig.env.coordinator.requestPlaying(singleID: rig.single.id, playing: false)
        #expect(!rig.single.wantsToPlay)  // no await needed
        rig.env.coordinator.requestPlaying(singleID: rig.single.id, playing: true)
        #expect(rig.single.wantsToPlay)
        rig.env.coordinator.requestPlaying(singleID: rig.single.id, playing: false)
        await settle()
        #expect(!rig.single.wantsToPlay)
    }

    @Test func unsupportedCommandsAreConsumedAndInert() async {
        let rig = await playing()
        rig.engine.emit(.remoteCommand(.unsupported))
        await settle()
        #expect(rig.single.wantsToPlay)
        #expect(rig.engine.pauseCount == 0)
        #expect(rig.engine.playCount == 0)
        #expect(rig.engine.stopCount == 0)
    }

    // MARK: The Picture in Picture window's own play/pause

    @Test func pipWindowPauseViaEngineStatusRoutesThroughCoordinator() async {
        let rig = await playing()
        rig.engine.emit(.status(.paused))  // AVKit paused the player; Spotter did not ask
        await settle()
        #expect(!rig.single.wantsToPlay)
        #expect(rig.env.runtime.calls.last == "clear")
        #expect(rig.engine.stopCount == 0)  // the window keeps its engine
    }

    @Test func pipWindowPlayViaEngineStatusRoutesThroughCoordinator() async {
        let rig = await playing()
        rig.engine.emit(.status(.paused))
        await settle()
        #expect(!rig.single.wantsToPlay)
        rig.engine.emit(.status(.playing))  // the window's Play
        await settle()
        #expect(rig.single.wantsToPlay)
        #expect(rig.env.runtime.calls.last != "clear")
    }

    @Test func ownPauseIsNotReportedBackAsAWindowCommand() async {
        let rig = await playing()
        await rig.env.coordinator.setPlaying(singleID: rig.single.id, playing: false)
        rig.engine.emit(.status(.paused))  // the confirmation of Spotter's own pause
        await settle()
        #expect(rig.engine.pauseCount == 1)  // exactly the one Spotter issued
        #expect(!rig.single.wantsToPlay)
    }

    @Test func pauseThenPlayWhileBackgroundedReusesEngineAfterAudio() async {
        let rig = await playing()
        rig.env.context(.games, .background)
        await settle()
        rig.engine.emit(.remoteCommand(.pause))
        await settle()
        #expect(rig.env.runtime.calls.last == "clear")
        rig.env.runtime.gateActivation()
        rig.engine.emit(.remoteCommand(.play))
        await settle()
        #expect(rig.engine.playCount == 0)  // audio is not active yet: the engine is not told to play
        #expect(rig.single.wantsToPlay)
        rig.env.runtime.openGate()
        await settle()
        #expect(rig.env.hub.engines.count == 1)
        #expect(rig.engine.loadCount == 1)
        #expect(rig.engine.stopCount == 0)
        #expect(rig.engine.playCount == 1)
        let log = rig.env.hub.log
        let demand = log.lastIndex(of: "runtime:demand")
        let play = log.firstIndex(of: "e1:play")
        #expect(demand != nil && play != nil, "\(log)")
        if let demand, let play { #expect(demand < play) }
    }

    // MARK: Now Playing ownership

    @Test func singleClaimsNowPlayingTilesAndStandardNever() async {
        let rig = await playing()
        #expect(rig.engine.claimCount >= 1)

        let standard = await playing(policy: .standard, pip: false)
        #expect(standard.engine.claimCount == 0)

        let tiles = PlaybackEnv()
        tiles.ready()
        tiles.context(.multiview)
        await tiles.coordinator.addToMultiview(F.request("t1"))
        await tiles.coordinator.addToMultiview(F.request("t2"))
        await settle()
        for engine in tiles.hub.engines {
            engine.emit(.status(.playing))
            #expect(engine.claimCount == 0)
        }
        #expect(!tiles.hub.engines.isEmpty)
    }

    @Test func claimOnReturnToActive() async {
        let rig = await playing()
        rig.env.context(.games, .background)
        await settle()
        let before = rig.engine.claimCount
        rig.env.context(.games, .active)
        await settle()
        #expect(rig.engine.claimCount > before)
    }
}
