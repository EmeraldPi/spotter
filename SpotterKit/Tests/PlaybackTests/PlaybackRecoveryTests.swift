import Foundation
import SpotterModels
import Testing
@testable import Playback

@MainActor
struct PlaybackRecoveryTests {
    private struct Rig {
        let controller: PlaybackController
        let factory: FakeEngineFactory
        let clock: ManualPlaybackClock
    }

    private func makeRig(keys: [String] = ["a", "b"]) -> Rig {
        let factory = FakeEngineFactory()
        let clock = ManualPlaybackClock()
        let queue = PlaybackQueue(candidates: keys.map(PlaybackFixtures.candidate), selected: PlaybackFixtures.id(keys[0]))!
        let request = PlaybackRequest(game: PlaybackFixtures.game(), kind: .broadcast, queue: queue)
        let controller = PlaybackController(request: request, engineFactory: factory.make, timing: clock.timing)
        return Rig(controller: controller, factory: factory, clock: clock)
    }

    /// Starts the controller and reports the first engine as playing.
    private func startPlaying(_ rig: Rig) async {
        rig.controller.start(role: .primary)
        await settle()
        rig.factory.engines[0].emit(.status(.playing))
    }

    private func retries(_ engine: FakePlaybackEngine) -> Int { engine.log.filter { $0 == "retry" }.count }

    // MARK: Retained recovery and fallback

    @Test func acceptedThenMovingAvoidsFullLoad() async {
        let rig = makeRig()
        await startPlaying(rig)
        let engine = rig.factory.engines[0]
        engine.retryResult = true
        engine.emit(.status(.rebuffering))
        engine.emit(.liveSourceReset)
        await rig.clock.advance(by: 1)
        #expect(retries(engine) == 1)
        engine.emit(.status(.playing))
        await settle()
        await rig.clock.advance(by: 100)
        #expect(rig.factory.engines.count == 1)
        #expect(engine.stopCount == 0)
        #expect(retries(engine) == 1)
        #expect(rig.controller.status == .playing)
        #expect(rig.controller.recoveryMessage == nil)
    }

    @Test func falseRecoveryFallsBackToFullLoad() async {
        let rig = makeRig()
        await startPlaying(rig)
        let engine = rig.factory.engines[0]
        engine.emit(.liveSourceReset)
        await rig.clock.advance(by: 1)
        #expect(retries(engine) == 1)
        #expect(rig.factory.engines.count == 2)
        #expect(engine.stopCount == 1)
        #expect(rig.factory.engines[1].loadCount == 1)
        #expect(rig.controller.status == .reconnecting)
        #expect(rig.controller.recoveryMessage == "Reconnecting…")
        rig.factory.engines[1].emit(.status(.playing))
        #expect(rig.controller.status == .playing)
        #expect(rig.controller.recoveryMessage == nil)
        await rig.clock.advance(by: 100)
        #expect(rig.factory.engines.count == 2)
    }

    @Test func acceptedThenStalledStopsAndReloads() async {
        let rig = makeRig()
        await startPlaying(rig)
        let engine = rig.factory.engines[0]
        engine.retryResult = true
        engine.emit(.status(.rebuffering))
        engine.emit(.liveSourceReset)
        await rig.clock.advance(by: 1)
        #expect(retries(engine) == 1)
        await rig.clock.advance(by: 44)
        #expect(rig.factory.engines.count == 1)
        #expect(engine.stopCount == 0)
        await rig.clock.advance(by: 1)
        #expect(rig.factory.engines.count == 2)
        #expect(engine.stopCount == 1)
        #expect(retries(engine) == 1)
        #expect(retries(rig.factory.engines[1]) == 0)
    }

    @Test func acceptedNoOpWhilePlayingIsNotARecovery() async {
        let rig = makeRig()
        await startPlaying(rig)
        let engine = rig.factory.engines[0]
        engine.retryResult = true
        engine.emit(.liveSourceReset)
        await rig.clock.advance(by: 1)
        #expect(retries(engine) == 1)
        engine.emit(.status(.playing))  // a replayed, stale `.playing` is not a new edge
        await settle()
        await rig.clock.advance(by: 44)
        #expect(rig.factory.engines.count == 1)
        await rig.clock.advance(by: 1)
        #expect(rig.factory.engines.count == 2)
    }

    @Test func watchdogNeverRepeatsRetryOnStuckSession() async {
        let rig = makeRig()
        await startPlaying(rig)
        let engine = rig.factory.engines[0]
        let oldAttempt = engine.lastAttemptID!
        engine.retryResult = true
        engine.emit(.status(.rebuffering))
        engine.emit(.liveSourceReset)
        await rig.clock.advance(by: 46)
        #expect(rig.factory.engines.count == 2)
        engine.emit(.liveSourceReset, attempt: oldAttempt)
        await rig.clock.advance(by: 10)
        #expect(rig.factory.engines.count == 2)
        #expect(retries(engine) == 1)

        // A later reset in the same episode never retains again: it waits the next rung and loads fresh.
        let second = rig.factory.engines[1]
        second.emit(.status(.playing))
        await settle()
        second.emit(.status(.rebuffering))
        second.emit(.liveSourceReset)
        await rig.clock.advance(by: 1)
        #expect(rig.factory.engines.count == 2)
        await rig.clock.advance(by: 1)
        #expect(rig.factory.engines.count == 3)
        #expect(retries(second) == 0)
        #expect(retries(engine) == 1)
        #expect(rig.controller.recoveryAttemptsSpent == 2)
    }

    @Test func backoffIsOneTwoFourEightThenStops() async {
        let rig = makeRig()
        await startPlaying(rig)
        let engine = rig.factory.engines[0]
        engine.retryResult = true
        engine.emit(.status(.rebuffering))
        engine.emit(.liveSourceReset)
        await rig.clock.advance(by: 1)  // t=1 retained retry
        #expect(rig.factory.engines.count == 1)
        await rig.clock.advance(by: 45)  // t=46 timeout → stop → fresh load #1
        #expect(rig.factory.engines.count == 2)
        await rig.clock.advance(by: 45)  // t=91 no motion
        #expect(rig.factory.engines.count == 2)
        await rig.clock.advance(by: 1)
        #expect(rig.factory.engines.count == 2)
        await rig.clock.advance(by: 1)  // t=93 after 2 s → load #2
        #expect(rig.factory.engines.count == 3)
        await rig.clock.advance(by: 45)  // t=138
        await rig.clock.advance(by: 3)
        #expect(rig.factory.engines.count == 3)
        await rig.clock.advance(by: 1)  // t=142 after 4 s → load #3
        #expect(rig.factory.engines.count == 4)
        await rig.clock.advance(by: 45)  // t=187
        await rig.clock.advance(by: 7)
        #expect(rig.factory.engines.count == 4)
        await rig.clock.advance(by: 1)  // t=195 after 8 s → load #4
        #expect(rig.factory.engines.count == 5)
        #expect(rig.controller.status == .reconnecting)
        await rig.clock.advance(by: 45)  // t=240 → exhausted
        #expect(rig.controller.status == .failed)
        #expect(rig.controller.problem == .recoveryExhausted)
        #expect(rig.controller.isTerminal)
        #expect(!rig.controller.wantsToPlay)
        await rig.clock.advance(by: 1000)
        #expect(rig.factory.engines.count == 5)
        #expect(rig.factory.engines.allSatisfy { $0.stopCount == 1 })
        #expect(rig.factory.engines.map(retries) == [1, 0, 0, 0, 0])
        #expect(rig.clock.pendingSleeps == 0)
        #expect(rig.controller.recoveryMessage == nil)
    }

    @Test func duplicateSignalsCoalesce() async {
        let rig = makeRig()
        await startPlaying(rig)
        let engine = rig.factory.engines[0]
        engine.emit(.liveSourceReset)
        engine.emit(.liveSourceReset)
        engine.emit(.liveSourceReset)
        await rig.clock.advance(by: 1)
        #expect(rig.factory.engines.count == 2)
        #expect(retries(engine) == 1)
        #expect(rig.controller.recoveryAttemptsSpent == 1)
        await rig.clock.advance(by: 1)
        #expect(rig.factory.engines.count == 2)
    }

    @Test func loadThrowAndErrorEventCountOnce() async {
        let rig = makeRig()
        rig.factory.behavior = .failing(PlaybackProblem.unavailable)
        rig.controller.start(role: .primary)
        await settle()
        let first = rig.factory.engines[0]
        first.emit(.failed(.unavailable))  // late duplicate for the same attempt
        await settle()
        #expect(first.stopCount == 1)
        #expect(rig.controller.problem == nil)
        await rig.clock.advance(by: 1)
        #expect(rig.factory.engines.count == 2)
        await rig.clock.advance(by: 1)
        #expect(rig.factory.engines.count == 2)  // next rung waits 2 s
        await rig.clock.advance(by: 1)
        #expect(rig.factory.engines.count == 3)

        // Event first, then the load unwinding: still one signal.
        let gated = makeRig()
        gated.factory.behavior = .gated
        gated.controller.start(role: .primary)
        await settle()
        let engine = gated.factory.engines[0]
        engine.emit(.failed(.unavailable))
        engine.releaseGate()
        await settle()
        await gated.clock.advance(by: 1)
        #expect(gated.factory.engines.count == 2)
        #expect(engine.stopCount == 1)
        #expect(gated.controller.recoveryAttemptsSpent == 1)
    }

    @Test func healthyForThirtySecondsRearmsButBriefPlayingDoesNot() async {
        let rig = makeRig()
        await startPlaying(rig)
        rig.factory.engines[0].emit(.liveSourceReset)
        await rig.clock.advance(by: 1)
        let second = rig.factory.engines[1]
        second.emit(.status(.playing))
        await settle()
        #expect(rig.controller.recoveryAttemptsSpent == 1)
        await rig.clock.advance(by: 10)
        second.emit(.status(.rebuffering))
        second.emit(.status(.playing))
        await settle()
        #expect(rig.clock.pendingSleeps == 1)  // only the re-armed healthy timer
        await rig.clock.advance(by: 29)
        #expect(rig.controller.recoveryAttemptsSpent == 1)
        await rig.clock.advance(by: 1)
        #expect(rig.controller.recoveryAttemptsSpent == 0)
        #expect(!rig.controller.hasSpentRetainedRetry)
    }

    @Test func pauseAfterRecoveryBeforeThirtySecondsDoesNotRearm() async {
        let rig = makeRig()
        await startPlaying(rig)
        rig.factory.engines[0].emit(.liveSourceReset)
        await rig.clock.advance(by: 1)
        let second = rig.factory.engines[1]
        second.emit(.status(.playing))
        await settle()
        #expect(rig.controller.recoveryAttemptsSpent == 1)
        await rig.clock.advance(by: 29)
        rig.controller.pause()  // the engine's `.paused` event never arrives
        await settle()
        #expect(rig.clock.pendingSleeps == 0)
        await rig.clock.advance(by: 5)
        #expect(rig.controller.recoveryAttemptsSpent == 1)
        // Even an expiry that slips past cancellation is guarded by play intent.
        #expect(!rig.controller.wantsToPlay)
    }

    // MARK: Intent and cancellation

    @Test func pauseCloseSuspendAndSwitchCancelRecovery() async {
        // pause
        let paused = makeRig()
        await startPlaying(paused)
        paused.factory.engines[0].emit(.liveSourceReset)
        paused.controller.pause()
        await paused.clock.advance(by: 100)
        #expect(paused.factory.engines.count == 1)
        #expect(paused.controller.status == .paused)
        #expect(paused.controller.problem == nil)
        #expect(paused.clock.pendingSleeps == 0)
        // an invalidated session reloads only on explicit Play
        paused.controller.play()
        await settle()
        #expect(paused.factory.engines.count == 2)

        // close
        let closed = makeRig()
        await startPlaying(closed)
        closed.factory.engines[0].emit(.liveSourceReset)
        closed.controller.stop()
        await closed.clock.advance(by: 100)
        #expect(closed.factory.engines.count == 1)
        #expect(closed.controller.status == .idle)
        #expect(closed.controller.problem == nil)
        #expect(closed.clock.pendingSleeps == 0)

        // suspend
        let suspended = makeRig()
        await startPlaying(suspended)
        suspended.factory.engines[0].emit(.liveSourceReset)
        suspended.controller.suspend()
        await suspended.clock.advance(by: 100)
        #expect(suspended.factory.engines.count == 1)
        #expect(suspended.controller.problem == nil)
        #expect(suspended.clock.pendingSleeps == 0)

        // switch
        let switched = makeRig()
        await startPlaying(switched)
        switched.factory.engines[0].emit(.liveSourceReset)
        #expect(switched.controller.tryNextStream())
        await switched.clock.advance(by: 100)
        #expect(switched.factory.engines.count == 2)
        #expect(switched.factory.engines[1].loadedCandidates == [PlaybackFixtures.id("b").rawValue])
    }

    @Test func pauseDuringFullLoadRungCancels() async {
        let rig = makeRig()
        await startPlaying(rig)
        rig.factory.engines[0].emit(.liveSourceReset)
        rig.factory.behavior = .gated
        await rig.clock.advance(by: 1)
        #expect(rig.factory.engines.count == 2)
        rig.controller.pause()
        #expect(rig.factory.engines[1].stopCount == 1)
        rig.factory.engines[1].releaseGate()
        await rig.clock.advance(by: 200)
        #expect(rig.factory.engines.count == 2)
        #expect(rig.controller.status == .paused)
        #expect(rig.controller.problem == nil)
        #expect(rig.clock.pendingSleeps == 0)
    }

    @Test func sourceSwitchDuringRecoveryDropsLateEvents() async {
        let rig = makeRig()
        await startPlaying(rig)
        let old = rig.factory.engines[0]
        let oldAttempt = old.lastAttemptID!
        old.emit(.liveSourceReset)
        #expect(rig.controller.tryNextStream())
        await settle()
        old.emit(.liveSourceReset, attempt: oldAttempt)
        old.emit(.failed(.unavailable), attempt: oldAttempt)
        old.emit(.status(.ended), attempt: oldAttempt)
        await rig.clock.advance(by: 200)
        #expect(rig.factory.engines.count == 2)
        #expect(rig.controller.status == .loading)
        #expect(rig.controller.problem == nil)
        #expect(rig.controller.currentCandidate.id == PlaybackFixtures.id("b"))
    }

    @Test func oldAttemptFailureCannotRestartNewChannel() async {
        let rig = makeRig()
        rig.factory.behavior = .gated
        rig.controller.start(role: .primary)
        await settle()
        let old = rig.factory.engines[0]
        #expect(rig.controller.tryNextStream())
        await settle()
        old.emit(.failed(.unavailable), attempt: old.lastAttemptID!)
        old.releaseGate()
        await rig.clock.advance(by: 100)
        #expect(rig.factory.engines.count == 2)
        #expect(rig.controller.recoveryMessage == nil)
        #expect(rig.factory.engines[1].stopCount == 0)
    }

    // MARK: Refusals, next and retry

    @Test func connectionLimitDoesNotAutoRetry() async {
        let rig = makeRig()
        await startPlaying(rig)
        rig.factory.engines[0].emit(.failed(.connectionLimit))
        await rig.clock.advance(by: 1000)
        #expect(rig.factory.engines.count == 1)
        #expect(rig.controller.problem == .connectionLimit)
        #expect(rig.controller.isTerminal)
        #expect(rig.controller.recoveryMessage == nil)
    }

    @Test func rateLimitDoesNotAutoRetry() async {
        let rig = makeRig()
        rig.factory.behavior = .failing(PlaybackProblem.rateLimited)
        rig.controller.start(role: .primary)
        await rig.clock.advance(by: 1000)
        #expect(rig.factory.engines.count == 1)
        #expect(rig.controller.problem == .rateLimited)
        #expect(rig.controller.isTerminal)
    }

    @Test(arguments: [
        PlaybackProblem.sourceUnavailable, .refused, .certificateRejected, .unsupported, .storage, .audioSession,
    ])
    func otherRefusalsAreTerminal(problem: PlaybackProblem) async {
        let rig = makeRig()
        await startPlaying(rig)
        rig.factory.engines[0].emit(.failed(problem))
        await rig.clock.advance(by: 1000)
        #expect(rig.factory.engines.count == 1)
        #expect(rig.controller.problem == problem)
        #expect(rig.controller.isTerminal)
        #expect(!rig.controller.wantsToPlay)
        // Context changes cannot revive it.
        rig.controller.resume(role: .primary)
        rig.controller.play()
        await settle()
        #expect(rig.factory.engines.count == 1)
    }

    @Test func tryNextChangesChannelAndResetsBudget() async {
        let rig = makeRig(keys: ["a", "b"])
        await startPlaying(rig)
        rig.factory.engines[0].emit(.liveSourceReset)
        await rig.clock.advance(by: 1)
        #expect(rig.controller.recoveryAttemptsSpent == 1)
        #expect(rig.controller.hasNextStream)
        #expect(rig.controller.tryNextStream())
        await settle()
        #expect(rig.controller.currentCandidate.id == PlaybackFixtures.id("b"))
        #expect(rig.controller.recoveryAttemptsSpent == 0)
        #expect(!rig.controller.hasSpentRetainedRetry)
        #expect(rig.factory.engines.last!.loadedCandidates == [PlaybackFixtures.id("b").rawValue])
        #expect(rig.controller.wantsToPlay)
        // Exhausted: current stays, Next is disabled.
        #expect(!rig.controller.hasNextStream)
        #expect(!rig.controller.tryNextStream())
        #expect(rig.controller.currentCandidate.id == PlaybackFixtures.id("b"))
        await settle()
        #expect(rig.factory.engines.count == 3)
    }

    @Test func tryNextHonoursExclusions() async {
        let rig = makeRig(keys: ["a", "b", "c"])
        await startPlaying(rig)
        #expect(rig.controller.tryNextStream(excluding: [PlaybackFixtures.id("b")]))
        #expect(rig.controller.currentCandidate.id == PlaybackFixtures.id("c"))
    }

    @Test func explicitRetryReloadsCurrentAfterExhaustionAndRefusal() async {
        let rig = makeRig()
        await startPlaying(rig)
        rig.factory.engines[0].emit(.failed(.refused))
        #expect(rig.controller.isTerminal)
        rig.controller.retry()
        await settle()
        #expect(rig.factory.engines.count == 2)
        #expect(rig.factory.engines[1].loadedCandidates == [PlaybackFixtures.id("a").rawValue])
        #expect(!rig.controller.isTerminal)
        #expect(rig.controller.problem == nil)
        #expect(rig.controller.wantsToPlay)
        #expect(rig.controller.status == .loading)
    }

    @Test func endedNeverRevivesWithBarePlay() async {
        let rig = makeRig()
        await startPlaying(rig)
        rig.factory.engines[0].emit(.status(.ended))
        #expect(rig.controller.status == .ended)
        rig.controller.play()
        rig.controller.resume(role: .primary)
        await settle()
        #expect(rig.factory.engines.count == 1)
        #expect(rig.controller.status == .ended)
        rig.controller.retry()
        await settle()
        #expect(rig.factory.engines.count == 2)
        #expect(rig.controller.wantsToPlay)
    }

    @Test func transientUnavailableEntersRecoveryWithoutAProblem() async {
        let rig = makeRig()
        await startPlaying(rig)
        rig.factory.engines[0].emit(.failed(.unavailable))
        #expect(rig.controller.problem == nil)
        #expect(!rig.controller.isTerminal)
        #expect(rig.factory.engines[0].stopCount == 1)
        #expect(rig.controller.status == .reconnecting)
        #expect(rig.controller.recoveryMessage == "Reconnecting…")
        await rig.clock.advance(by: 1)
        #expect(rig.factory.engines.count == 2)
        #expect(retries(rig.factory.engines[0]) == 0)
    }

    // MARK: Copy and notice

    @Test(arguments: [
        (PlaybackProblem.unavailable, "This stream is temporarily unavailable."),
        (.sourceUnavailable, "This stream is no longer available from an enabled source."),
        (
            .connectionLimit,
            "Your IPTV provider's connection limit was reached. Remove another stream or wait, then retry."
        ),
        (.rateLimited, "The provider is limiting requests. Wait before retrying."),
        (.refused, "The provider refused this stream. Check your source or try another stream."),
        (.certificateRejected, "The server's certificate couldn't be verified."),
        (.unsupported, "This stream couldn't be played in Spotter."),
        (.storage, "There isn't enough storage to play this stream. Free some space, then retry."),
        (.audioSession, "Audio couldn't be started. Try again."),
        (.recoveryExhausted, "Couldn't reconnect to this stream."),
    ])
    func pinnedProblemCopy(problem: PlaybackProblem, text: String) {
        #expect(problem.message == text)
    }

    @Test func pinnedRecoveryStrings() {
        #expect(PlaybackRecoveryPolicy.reconnectingMessage == "Reconnecting…")
        #expect(PlaybackRecoveryPolicy.liveResumeNotice == "Playback resumed at the current live position.")
        #expect(PlaybackRecoveryPolicy.delays == [.seconds(1), .seconds(2), .seconds(4), .seconds(8)])
        #expect(PlaybackRecoveryPolicy.observationBudget == .seconds(45))
        #expect(PlaybackRecoveryPolicy.healthyRearm == .seconds(30))
        #expect(PlaybackRecoveryPolicy.noticeLifetime == .seconds(5))
    }

    @Test func liveResumeClampedNoticeClears() async {
        let rig = makeRig()
        await startPlaying(rig)
        let engine = rig.factory.engines[0]
        engine.emit(.liveResumeClamped)
        #expect(rig.controller.notice == "Playback resumed at the current live position.")
        await rig.clock.advance(by: 4)
        #expect(rig.controller.notice != nil)
        await rig.clock.advance(by: 1)
        #expect(rig.controller.notice == nil)

        // An older expiry cannot clear a newer notice.
        engine.emit(.liveResumeClamped)
        await rig.clock.advance(by: 3)
        engine.emit(.liveResumeClamped)
        await rig.clock.advance(by: 2)  // the first notice's expiry time
        #expect(rig.controller.notice != nil)
        await rig.clock.advance(by: 3)
        #expect(rig.controller.notice == nil)

        // Cleared immediately by a new load, suspend and terminal failure.
        engine.emit(.liveResumeClamped)
        rig.controller.suspend()
        #expect(rig.controller.notice == nil)
        engine.emit(.liveResumeClamped)  // dropped: the engine was released
        #expect(rig.controller.notice == nil)

        rig.controller.start(role: .primary)
        await settle()
        let second = rig.factory.engines.last!
        second.emit(.liveResumeClamped)
        #expect(rig.controller.notice != nil)
        rig.controller.retry()
        #expect(rig.controller.notice == nil)
        await settle()
        let third = rig.factory.engines.last!
        third.emit(.liveResumeClamped)
        third.emit(.failed(.refused))
        #expect(rig.controller.notice == nil)
        #expect(rig.clock.pendingSleeps == 0)
    }
}
