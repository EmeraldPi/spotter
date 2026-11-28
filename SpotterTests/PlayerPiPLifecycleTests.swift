import Foundation
import Playback
import SpotterModels
import SwiftUI
import Testing
@testable import Spotter

/// The background/Picture in Picture contract of the full-screen single player, driven through the real
/// coordinator and controller with fakes only.
@MainActor
@Suite struct PlayerPiPLifecycleTests {
    typealias F = PlaybackAppFixtures

    private struct Rig {
        let env: PlaybackEnv
        let clock: ManualPlaybackClock
        let single: PlaybackController
        let engine: FakePlaybackEngine
    }

    /// A foreground single playing on its first engine, with Picture in Picture reported active when asked.
    private func playing(
        policy: PlaybackSessionPolicy = .pictureInPicture, pip: Bool = true, keys: [String] = ["s1"]
    ) async -> Rig {
        let clock = ManualPlaybackClock()
        let env = PlaybackEnv(singlePolicy: policy, clock: clock)
        env.ready()
        let request = PlaybackRequest(
            game: nil, kind: .name,
            queue: PlaybackQueue(
                candidates: keys.map { PlaybackCandidate(channel: F.channel($0), sourceName: "Source") },
                selected: F.id(keys[0]))!)
        await env.coordinator.play(request)
        await settle()
        let single = env.coordinator.singlePlayer!
        let engine = env.hub.engines[0]
        engine.emit(.status(.playing))
        if pip { env.coordinator.setPictureInPictureActive(singleID: single.id, active: true) }
        return Rig(env: env, clock: clock, single: single, engine: engine)
    }

    private func background(_ rig: Rig) async {
        rig.env.context(.games, .background)
        await settle()
    }

    // MARK: Background with and without Picture in Picture

    @Test func pipActiveKeepsSingleEngineAndAudioAcrossBackground() async {
        let rig = await playing()
        let clears = rig.env.runtime.clearCount
        await background(rig)
        #expect(rig.engine.stopCount == 0)
        #expect(rig.env.runtime.clearCount == clears)
        #expect(rig.env.runtime.demands.last?.keepsScreenAwake == false)
        #expect(rig.env.runtime.demands.last?.needsAudio == true)
        rig.env.context(.games, .active)
        await settle()
        #expect(rig.env.runtime.demands.last?.keepsScreenAwake == true)
        #expect(rig.engine.stopCount == 0)
    }

    @Test func staleBackgroundDemandUpdateNeverRunsAfterAClose() async {
        let rig = await playing()
        let demands = rig.env.runtime.demands.count
        rig.env.context(.games, .background)  // queues the (false, true) re-issue
        rig.env.coordinator.closeSingle(id: rig.single.id)  // clears demand before that task starts
        await settle()
        #expect(rig.env.runtime.calls.last == "clear")
        #expect(rig.env.runtime.demands.count == demands)
    }

    @Test func staleForegroundDemandUpdateNeverRunsAfterAClose() async {
        let rig = await playing()
        await background(rig)
        let demands = rig.env.runtime.demands.count
        rig.env.context(.games, .active)  // queues the (true, true) re-issue
        rig.env.coordinator.closeSingle(id: rig.single.id)
        await settle()
        #expect(rig.env.runtime.calls.last == "clear")
        #expect(rig.env.runtime.demands.count == demands)
    }

    @Test func foregroundAfterBackgroundHoldShowsPlayNotPause() async {
        let rig = await playing()
        await background(rig)
        rig.engine.emit(.failed(.unavailable))
        await rig.clock.advance(by: 60)
        #expect(rig.single.wantsToPlay)
        rig.env.context(.games, .active)
        await settle()
        #expect(!rig.single.wantsToPlay)
        #expect(rig.env.runtime.calls.last == "clear")
    }

    @Test func foregroundWithPlayIntentAfterSuspendedVideoReleaseShowsPlay() async {
        let rig = await playing()
        rig.engine.needsForegroundVideoRestore = true
        rig.env.coordinator.setPictureInPictureActive(singleID: rig.single.id, active: false)
        await background(rig)  // no PiP: the coordinator suspends and discards the driver
        #expect(rig.engine.stopCount == 1)
        rig.env.context(.games, .active)
        await settle()
        #expect(!rig.single.wantsToPlay)
        #expect(rig.env.hub.engines.count == 1)
    }

    @Test func withoutPiPBackgroundStillSuspendsAndClears() async {
        let rig = await playing(pip: false)
        await background(rig)
        #expect(rig.engine.stopCount == 1)
        #expect(rig.env.runtime.calls.last == "clear")
    }

    @Test func pipEndingInBackgroundFallsBackToSuspend() async {
        let rig = await playing()
        await background(rig)
        #expect(rig.engine.stopCount == 0)
        rig.env.coordinator.setPictureInPictureActive(singleID: rig.single.id, active: false)
        await settle()
        #expect(rig.engine.stopCount == 1)
        #expect(rig.env.runtime.calls.last == "clear")
    }

    @Test func pausedInPiPDropsAudioDemandButKeepsEngineForGrace() async {
        let rig = await playing()
        await background(rig)
        await rig.env.coordinator.setPlaying(singleID: rig.single.id, playing: false)
        await settle()
        #expect(rig.engine.stopCount == 0)
        #expect(rig.engine.pauseCount == 1)
        #expect(rig.env.runtime.calls.last == "clear")
    }

    @Test func interruptionDuringPiPStillSuspends() async {
        let rig = await playing()
        rig.env.coordinator.start()  // installs the runtime event hook
        await background(rig)
        rig.env.runtime.send(.interruptionBegan)
        await settle()
        #expect(rig.engine.stopCount == 1)
        #expect(rig.env.runtime.calls.last == "clear")
    }

    // MARK: Recovery in the background

    @Test func backgroundRecoveryNeverBuildsAReplacementEngine() async {
        let rig = await playing()
        await background(rig)
        rig.engine.emit(.failed(.unavailable))
        for _ in 0..<16 { await rig.clock.advance(by: 4) }  // 1 + 2 + 4 + 8 s of delays and the 45 s budget
        #expect(rig.env.hub.engines.count == 1)
        #expect(rig.env.hub.engines.allSatisfy { $0.loadCount <= 1 })
        #expect(rig.env.hub.liveCount == 0)
        #expect(rig.env.runtime.calls.last == "clear")
        #expect(!rig.single.isPictureInPictureActive)
        #expect(rig.single.wantsToPlay)
        // Returning to the foreground does not restart it; an explicit Play does.
        rig.env.context(.games, .active)
        await settle()
        #expect(rig.env.hub.engines.count == 1)
        await rig.env.coordinator.setPlaying(singleID: rig.single.id, playing: true)
        await settle()
        #expect(rig.env.hub.engines.count == 2)
        #expect(rig.env.hub.engines[1].loadCount == 1)
    }

    @Test func retainedRetryKeepsPictureInPictureOnSameEngine() async {
        let rig = await playing()
        await background(rig)
        let clears = rig.env.runtime.clearCount
        rig.engine.retryAccepts = true
        rig.engine.emit(.status(.rebuffering))
        rig.engine.emit(.liveSourceReset)
        await rig.clock.advance(by: 1)
        #expect(rig.engine.retryCount == 1)
        rig.engine.emit(.status(.playing))  // a real nonplaying -> playing edge
        await settle()
        await rig.clock.advance(by: 100)  // past the motion watchdog
        #expect(rig.env.hub.engines.count == 1)
        #expect(rig.engine.stopCount == 0)
        #expect(rig.env.runtime.clearCount == clears)  // audio demand never dropped, not even briefly
        #expect(rig.env.runtime.calls.last != "clear")
        #expect(rig.single.isPictureInPictureActive)
    }

    // MARK: Foreground commands during Picture in Picture

    @Test func nextDuringActivePictureInPictureEndsItAndLoadsInForeground() async {
        let rig = await playing(keys: ["s1", "s2"])
        await rig.env.coordinator.tryNext(singleID: rig.single.id)
        await settle()
        #expect(rig.engine.stopCount == 1)
        #expect(!rig.single.isPictureInPictureActive)
        #expect(rig.env.hub.engines.count == 2)
        #expect(rig.env.hub.engines[1].loadCount == 1)
        #expect(rig.env.runtime.demands.last?.keepsScreenAwake == true)
        #expect(rig.env.runtime.demands.last?.needsAudio == true)
    }

    @Test func addToMultiviewDuringPictureInPictureEndsIt() async {
        let rig = await playing()
        await rig.env.coordinator.addToMultiview(F.request("s1"), fromSingleID: rig.single.id)
        await settle()
        #expect(rig.env.coordinator.singlePlayer == nil)
        #expect(rig.engine.stopCount == 1)
        #expect(rig.env.hub.engines.count == 2)
        #expect(rig.env.hub.engines[1].policies == ["policy=standard"])
    }

    @Test func foregroundReturnWithReleasedVideoShowsPlayAndDoesNotReload() async {
        let rig = await playing()
        await background(rig)
        rig.engine.needsForegroundVideoRestore = true
        rig.env.context(.games, .active)
        await settle()
        #expect(rig.engine.stopCount == 1)
        #expect(!rig.single.wantsToPlay)
        #expect(rig.single.status == .paused)
        #expect(rig.env.hub.engines.count == 1)
        // Explicit Play reloads.
        await rig.env.coordinator.setPlaying(singleID: rig.single.id, playing: true)
        await settle()
        #expect(rig.env.hub.engines.count == 2)
    }

    @Test func closingPlayerDuringPiPClearsDemandAndStopsEngine() async {
        let rig = await playing()
        rig.env.coordinator.closeSingle(id: rig.single.id)
        await settle()
        #expect(rig.engine.stopCount == 1)
        #expect(rig.env.coordinator.singlePlayer == nil)
        #expect(rig.env.runtime.calls.last == "clear")
        #expect(rig.env.hub.engines.count == 1)
    }

    @Test func terminalFailureDuringBackgroundPiPClearsDemand() async {
        let rig = await playing()
        await background(rig)
        rig.engine.emit(.failed(.refused))
        await settle()
        #expect(rig.single.status == .failed)
        #expect(rig.engine.stopCount == 1)
        #expect(rig.env.runtime.calls.last == "clear")
        #expect(rig.env.hub.engines.count == 1)
    }

    @Test func pipFlagFromStaleSingleIDIsIgnored() async {
        let rig = await playing(pip: false)
        rig.env.coordinator.setPictureInPictureActive(singleID: UUID(), active: true)
        #expect(!rig.single.isPictureInPictureActive)
        await background(rig)
        #expect(rig.engine.stopCount == 1)
    }

    // MARK: Policy scope

    @Test func policyScopeAcrossSingleTilesAndTransfer() async {
        let rig = await playing(pip: false)
        #expect(rig.engine.policies == ["policy=pictureInPicture"])
        // The single moves into Multiview: its tile engine is `.standard`.
        await rig.env.coordinator.addToMultiview(F.request("s1"), fromSingleID: rig.single.id)
        await settle()
        rig.env.context(.multiview)
        await rig.env.coordinator.addToMultiview(F.request("t2"))
        await settle()
        let tileEngines = rig.env.hub.engines.dropFirst()
        #expect(tileEngines.count >= 2)
        for engine in tileEngines {
            #expect(engine.policies == ["policy=standard"])
            #expect(engine.seamCalls == ["policy=standard"])  // no claim, nativeRendering, subtitle or pip calls
        }
    }

    @Test func defaultCoordinatorKeepsStandardSinglePolicy() async {
        let rig = await playing(policy: .standard, pip: false)
        #expect(rig.engine.policies == ["policy=standard"])
        #expect(rig.engine.seamCalls == ["policy=standard"])
    }
}
