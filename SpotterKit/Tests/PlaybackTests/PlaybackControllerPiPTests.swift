import AVFoundation
import Foundation
import Testing
@testable import Playback

@MainActor
struct PlaybackControllerPiPTests {
    private struct Rig {
        let controller: PlaybackController
        let factory: FakeEngineFactory
        let clock: ManualPlaybackClock
        var lostCount: LostCounter
    }

    @MainActor final class LostCounter { var count = 0 }

    private func makeRig() -> Rig {
        let factory = FakeEngineFactory()
        let clock = ManualPlaybackClock()
        let queue = PlaybackQueue(
            candidates: [PlaybackFixtures.candidate("a"), PlaybackFixtures.candidate("b")],
            selected: PlaybackFixtures.id("a"))!
        let request = PlaybackRequest(game: PlaybackFixtures.game(), kind: .broadcast, queue: queue)
        let controller = PlaybackController(request: request, engineFactory: factory.make, timing: clock.timing)
        controller.sessionPolicy = .pictureInPicture
        let counter = LostCounter()
        controller.onPictureInPictureSourceLost = { counter.count += 1 }
        return Rig(controller: controller, factory: factory, clock: clock, lostCount: counter)
    }

    private func startPlaying(_ rig: Rig) async -> FakePlaybackEngine {
        rig.controller.start(role: .primary)
        await settle()
        let engine = rig.factory.engines[0]
        engine.emit(.status(.playing))
        return engine
    }

    private let transient = PlaybackEngineEvent.failed(.unavailable)

    @Test func pictureInPictureFlagReachesDriverAndIsReappliedAtInstall() async {
        let rig = makeRig()
        let engine = await startPlaying(rig)
        rig.controller.setPictureInPictureActive(true)
        #expect(rig.controller.isPictureInPictureActive)
        #expect(engine.log.last == "pip=true")
        rig.controller.setPictureInPictureActive(false)
        #expect(engine.log.last == "pip=false")
        rig.controller.setPictureInPictureActive(false)
        #expect(engine.log.filter { $0 == "pip=false" }.count == 1)  // equal writes are not forwarded
    }

    @Test func flagSetBeforeStartIsAppliedAfterPolicyAndBeforeLoad() async {
        let rig = makeRig()
        rig.controller.setPictureInPictureActive(true)
        rig.controller.start(role: .primary)
        await settle()
        let log = rig.factory.engines[0].log
        let policy = log.firstIndex(of: "policy=pictureInPicture")
        let pip = log.firstIndex(of: "pip=true")
        let load = log.firstIndex(of: "load-enter")
        #expect(policy != nil && pip != nil && load != nil, "\(log)")
        if let policy, let pip, let load { #expect(policy < pip && pip < load) }
    }

    @Test func releaseReportsSourceLossSynchronously() async {
        let rig = makeRig()
        let engine = await startPlaying(rig)
        rig.controller.setPictureInPictureActive(true)
        engine.emit(transient)  // no settle: everything below happened inside releaseEngine()
        #expect(rig.lostCount.count == 1)
        #expect(engine.stopCount == 1)
        #expect(!rig.controller.isPictureInPictureActive)
    }

    @Test func ownerSuspendInCallbackStartsNoRecovery() async {
        let rig = makeRig()
        let controller = rig.controller
        controller.onPictureInPictureSourceLost = { [weak controller] in controller?.suspend() }
        let engine = await startPlaying(rig)
        controller.setPictureInPictureActive(true)
        engine.emit(transient)
        await settle()
        #expect(rig.clock.pendingSleeps == 0)
        #expect(controller.status == .paused)
        #expect(rig.factory.engines.count == 1)
        await rig.clock.advance(by: 60)
        #expect(rig.factory.engines.count == 1)
        #expect(controller.isAwaitingExplicitPlay)
    }

    @Test func replacementGateFalseCreatesNoEngine() async {
        let rig = makeRig()
        let engine = await startPlaying(rig)
        rig.controller.replacementGate = { false }
        engine.emit(transient)
        for _ in 0..<20 { await rig.clock.advance(by: 4) }  // through 1+2+4+8 s and the 45 s budget
        #expect(rig.factory.engines.count == 1)
        #expect(rig.controller.status == .paused)
        #expect(rig.controller.wantsToPlay)
        #expect(rig.factory.engines[0].log.filter { $0 == "load-enter" }.count == 1)
        #expect(rig.clock.pendingSleeps == 0)
    }

    @Test func retainedRetryKeepsPictureInPicture() async {
        let rig = makeRig()
        let engine = await startPlaying(rig)
        rig.controller.setPictureInPictureActive(true)
        engine.retryResult = true
        engine.emit(.status(.rebuffering))
        engine.emit(.liveSourceReset)
        await rig.clock.advance(by: 1)
        #expect(engine.log.filter { $0 == "retry" }.count == 1)
        engine.emit(.status(.playing))  // a real nonplaying -> playing edge satisfies the motion watchdog
        await settle()
        await rig.clock.advance(by: 100)
        #expect(rig.factory.engines.count == 1)
        #expect(engine.loadCount == 1)
        #expect(engine.stopCount == 0)
        #expect(rig.controller.status == .playing)
        #expect(rig.controller.isPictureInPictureActive)
        #expect(rig.lostCount.count == 0)
    }

    @Test func sameEngineSourceChangeForwardsFalseToDriver() async {
        let rig = makeRig()
        let engine = await startPlaying(rig)
        rig.controller.setPictureInPictureActive(true)
        engine.emit(.pictureSourceChanged)
        #expect(!rig.controller.isPictureInPictureActive)
        #expect(rig.lostCount.count == 1)
        #expect(engine.log.last == "pip=false")
        rig.controller.setPictureInPictureActive(true)
        rig.controller.setPictureInPictureActive(false)
        #expect(engine.log.suffix(2) == ["pip=true", "pip=false"])
    }

    @Test func backgroundHoldKeepsIntentThenForegroundPublishesPause() async {
        let rig = makeRig()
        let engine = await startPlaying(rig)
        rig.controller.replacementGate = { false }
        engine.emit(transient)
        for _ in 0..<5 { await rig.clock.advance(by: 4) }
        #expect(rig.controller.wantsToPlay)
        #expect(rig.controller.isAwaitingExplicitPlay)
        #expect(rig.controller.restoreAfterBackgroundIfNeeded())
        #expect(!rig.controller.wantsToPlay)
        #expect(rig.controller.isAwaitingExplicitPlay)
    }

    @Test func nextAfterHeldCandidateBecomesUnavailableClearsTheHold() async {
        let rig = makeRig()
        let engine = await startPlaying(rig)
        var open = false
        rig.controller.replacementGate = { open }
        engine.emit(transient)
        for _ in 0..<5 { await rig.clock.advance(by: 4) }
        #expect(rig.controller.isAwaitingExplicitPlay)
        // The held candidate is removed by a complete snapshot, then the audio gate is closed for Next.
        rig.controller.reconcile(
            channelsByID: [PlaybackFixtures.id("b"): PlaybackFixtures.channel("b")],
            enabledSources: [PlaybackFixtures.sourceID], completeSources: [PlaybackFixtures.sourceID])
        open = true
        rig.controller.audioGate = { false }
        #expect(rig.controller.tryNextStream())
        #expect(!rig.controller.isAwaitingExplicitPlay)
        #expect(rig.controller.wantsToPlay)
    }

    @Test func restoreRequirementIsCapturedBeforeTheEngineIsDetached() async {
        let rig = makeRig()
        let engine = await startPlaying(rig)
        engine.needsForegroundVideoRestore = true
        rig.controller.suspend()  // the coordinator's background suspend discards the driver
        #expect(rig.controller.wantsToPlay)
        #expect(rig.controller.restoreAfterBackgroundIfNeeded())
        #expect(!rig.controller.wantsToPlay)
        rig.controller.resume(role: .primary)
        await settle()
        #expect(rig.factory.engines.count == 1)
    }

    @Test func recoveryTokenIsRecheckedAfterAReleaseThatSuspended() async {
        let rig = makeRig()
        let controller = rig.controller
        controller.onPictureInPictureSourceLost = { [weak controller] in controller?.suspend() }
        let engine = await startPlaying(rig)
        engine.emit(transient)
        await rig.clock.advance(by: 1)  // the rung builds engine 2 and starts watching for motion
        #expect(rig.factory.engines.count == 2)
        controller.setPictureInPictureActive(true)
        await rig.clock.advance(by: 46)  // motion budget expires; the rung releases engine 2
        #expect(controller.status == .paused)
        #expect(rig.factory.engines.count == 2)
        // Foreground return: the cancelled rung left the explicit-play hold, so nothing restarts silently.
        #expect(controller.isAwaitingExplicitPlay)
        #expect(controller.restoreAfterBackgroundIfNeeded())
        #expect(!controller.wantsToPlay)
        controller.resume(role: .primary)
        await settle()
        await rig.clock.advance(by: 10)
        #expect(rig.factory.engines.count == 2)
    }

    @Test func releasedVideoThenSourceDisabledKeepsTheFailureOnForeground() async {
        let rig = makeRig()
        let engine = await startPlaying(rig)
        engine.needsForegroundVideoRestore = true
        rig.controller.suspend()  // released with the requirement captured
        // Only the CURRENT candidate goes away; the next one stays available.
        rig.controller.reconcile(
            channelsByID: [PlaybackFixtures.id("b"): PlaybackFixtures.channel("b")],
            enabledSources: [PlaybackFixtures.sourceID], completeSources: [PlaybackFixtures.sourceID])
        #expect(rig.controller.status == .failed)
        #expect(!rig.controller.restoreAfterBackgroundIfNeeded())
        #expect(rig.controller.status == .failed)
        #expect(rig.controller.problem == .sourceUnavailable)
        #expect(rig.controller.hasNextStream)
        #expect(rig.controller.tryNextStream())  // the failure UI's Try next stream still works
        await settle()
        #expect(rig.factory.engines.count == 2)
    }

    @Test func sameEngineSourceChangeCancellingAnActiveRecoveryHoldsForExplicitPlay() async {
        let rig = makeRig()
        let controller = rig.controller
        controller.onPictureInPictureSourceLost = { [weak controller] in controller?.suspend() }
        let engine = await startPlaying(rig)
        controller.setPictureInPictureActive(true)
        engine.retryResult = true
        engine.emit(.status(.rebuffering))
        engine.emit(.liveSourceReset)
        await rig.clock.advance(by: 1)  // retained retry accepted, watching for motion
        #expect(engine.log.filter { $0 == "retry" }.count == 1)
        engine.emit(.pictureSourceChanged)  // same engine: suspends and cancels the recovery
        #expect(controller.status == .paused)
        #expect(controller.isAwaitingExplicitPlay)
        #expect(!engine.needsForegroundVideoRestore)  // the driver never reported a release
        #expect(controller.restoreAfterBackgroundIfNeeded())
        #expect(!controller.wantsToPlay)
        controller.resume(role: .primary)
        await settle()
        await rig.clock.advance(by: 60)
        #expect(rig.factory.engines.count == 1)
    }

    @Test func sameEngineSourceChangeWithoutRecoveryKeepsOrdinarySuspendAndResume() async {
        let rig = makeRig()
        let controller = rig.controller
        controller.onPictureInPictureSourceLost = { [weak controller] in controller?.suspend() }
        let engine = await startPlaying(rig)
        controller.setPictureInPictureActive(true)
        engine.emit(.pictureSourceChanged)  // an ordinary exit: no recovery was running
        #expect(!controller.isAwaitingExplicitPlay)
        #expect(!controller.restoreAfterBackgroundIfNeeded())
        controller.resume(role: .primary)
        await settle()
        #expect(rig.factory.engines.count == 2)
        #expect(controller.wantsToPlay)
    }

    @Test func standardPolicyNeverCapturesOrConsumesTheRestoreRequirement() async {
        let rig = makeRig()
        rig.controller.sessionPolicy = .standard
        let engine = await startPlaying(rig)
        engine.needsForegroundVideoRestore = true
        rig.controller.suspend()
        #expect(!rig.controller.restoreAfterBackgroundIfNeeded())
        rig.controller.resume(role: .primary)  // today's foreground path still reloads
        await settle()
        #expect(rig.factory.engines.count == 2)
        #expect(rig.controller.wantsToPlay)
    }

    @Test func restoreAfterBackgroundReleasesEngineAndRequiresExplicitPlay() async {
        let rig = makeRig()
        let engine = await startPlaying(rig)
        engine.needsForegroundVideoRestore = true
        #expect(rig.controller.restoreAfterBackgroundIfNeeded())
        #expect(engine.stopCount == 1)
        #expect(rig.controller.status == .paused)
        #expect(!rig.controller.wantsToPlay)
        // An owner resume (the foreground path) never reloads it silently.
        rig.controller.resume(role: .primary)
        await settle()
        #expect(rig.factory.engines.count == 1)
        // Only an explicit Play does.
        rig.controller.play()
        await settle()
        #expect(rig.factory.engines.count == 2)
        #expect(rig.factory.engines[1].loadCount == 1)
        #expect(!rig.controller.isAwaitingExplicitPlay)
    }

    @Test func restoreIsNoOpWhenVideoRetained() async {
        let rig = makeRig()
        let engine = await startPlaying(rig)
        #expect(!rig.controller.restoreAfterBackgroundIfNeeded())
        #expect(engine.stopCount == 0)
        #expect(rig.controller.status == .playing)
    }
}
