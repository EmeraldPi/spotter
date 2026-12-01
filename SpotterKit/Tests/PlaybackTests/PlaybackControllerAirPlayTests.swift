import Foundation
import Testing
@testable import Playback

@MainActor
struct PlaybackControllerAirPlayTests {
    private func makeController() -> (PlaybackController, FakeEngineFactory) {
        let factory = FakeEngineFactory()
        let request = PlaybackRequest(
            game: nil, kind: .name,
            queue: PlaybackQueue(candidates: [PlaybackFixtures.candidate("a")], selected: PlaybackFixtures.id("a"))!)
        let controller = PlaybackController(request: request, engineFactory: factory.make, timing: .live)
        controller.sessionPolicy = .pictureInPicture
        return (controller, factory)
    }

    private func index(of entry: String, in log: [String]) -> Int? { log.firstIndex(of: entry) }

    @Test func airPlayStateFollowsEvents() async {
        let (controller, factory) = makeController()
        controller.start(role: .primary)
        await settle()
        let engine = factory.engines[0]
        let local = PlaybackAirPlayState(pictureStaysLocal: true, pictureCanMoveToReceiver: false)
        engine.emit(.airPlay(local))
        #expect(controller.airPlay == local)
        engine.emit(.airPlay(.none))
        #expect(controller.airPlay == .none)
    }

    @Test func showOnTVCallsReceiverOnlyWhileMovable() async {
        let (controller, factory) = makeController()
        controller.start(role: .primary)
        await settle()
        let engine = factory.engines[0]
        controller.showVideoOnReceiver()
        #expect(!engine.log.contains("receiverVideo=true"))
        engine.emit(.airPlay(PlaybackAirPlayState(pictureStaysLocal: true, pictureCanMoveToReceiver: false)))
        controller.showVideoOnReceiver()
        #expect(!engine.log.contains("receiverVideo=true"))
        engine.emit(.airPlay(PlaybackAirPlayState(pictureStaysLocal: true, pictureCanMoveToReceiver: true)))
        controller.showVideoOnReceiver()
        #expect(engine.log.filter { $0 == "receiverVideo=true" }.count == 1)
    }

    @Test func screenMirroredIsAppliedImmediatelyAndReappliedOnNewEngine() async {
        let (controller, factory) = makeController()
        controller.start(role: .primary)
        await settle()
        controller.setScreenMirrored(true)
        #expect(factory.engines[0].log.contains("mirrored=true"))
        controller.stop()
        controller.start(role: .primary)
        await settle()
        let log = factory.engines[1].log
        let mirrored = index(of: "mirrored=true", in: log)
        let load = index(of: "load-enter", in: log)
        #expect(mirrored != nil && load != nil)
        if let mirrored, let load { #expect(mirrored < load) }
    }

    @Test func initialMirroredStateBeforeFirstLoadIsApplied() async {
        let (controller, factory) = makeController()
        controller.setScreenMirrored(true)
        controller.start(role: .primary)
        await settle()
        let log = factory.engines[0].log
        let mirrored = index(of: "mirrored=true", in: log)
        let load = index(of: "load-enter", in: log)
        #expect(mirrored != nil && load != nil)
        if let mirrored, let load { #expect(mirrored < load) }
    }

    @Test func notMirroredNeverCallsTheEngine() async {
        let (controller, factory) = makeController()
        controller.start(role: .primary)
        await settle()
        #expect(!factory.engines[0].log.contains { $0.hasPrefix("mirrored=") })
    }

    @Test func showOnTVKeepsGravityAndEngine() async {
        let (controller, factory) = makeController()
        controller.start(role: .primary)
        await settle()
        let engine = factory.engines[0]
        engine.emit(.airPlay(PlaybackAirPlayState(pictureStaysLocal: true, pictureCanMoveToReceiver: true)))
        controller.showVideoOnReceiver()
        #expect(factory.engines.count == 1)
        #expect(engine.log.contains("receiverVideo=true"))
        #expect(!engine.log.contains { $0.hasPrefix("gravity=") })
        #expect(engine.log.filter { $0 == "load-enter" }.count == 1)
    }

    // MARK: Moving the picture to the receiver (Task 4 Phase 1)

    private let movable = PlaybackAirPlayState(pictureStaysLocal: true, pictureCanMoveToReceiver: true)
    private let stuckLocal = PlaybackAirPlayState(pictureStaysLocal: true, pictureCanMoveToReceiver: false)
    private func receiverCalls(_ engine: FakePlaybackEngine, _ value: Bool = true) -> Int {
        engine.log.filter { $0 == "receiverVideo=\(value)" }.count
    }

    @Test func capabilityAloneNeverMovesThePicture() async {
        let (controller, factory) = makeController()
        controller.start(role: .primary)
        await settle()
        let engine = factory.engines[0]
        engine.emit(.airPlay(movable))
        #expect(receiverCalls(engine) == 0)
        #expect(!controller.isReceiverMovePending)  // the button stays available: the receiver is unknown
        controller.stop()
        controller.start(role: .primary)
        await settle()
        #expect(receiverCalls(factory.engines[1]) == 0)
    }

    @Test func viewerChoiceMovesOnceAndHidesTheButtonWhilePending() async {
        let (controller, factory) = makeController()
        controller.start(role: .primary)
        await settle()
        let engine = factory.engines[0]
        engine.emit(.airPlay(movable))
        controller.showVideoOnReceiver()
        #expect(receiverCalls(engine) == 1)
        #expect(controller.isReceiverMovePending)
        controller.showVideoOnReceiver()
        engine.emit(.airPlay(movable))
        #expect(receiverCalls(engine) == 1)
    }

    @Test func passiveConfirmationWithoutArmingStaysLocal() async {
        let (controller, factory) = makeController()
        controller.start(role: .primary)
        await settle()
        // A pre-existing route reports its confirmation at bind time, with no tap and no observed transition:
        // the picture must stay local. Ground truth is still recorded for the notice.
        factory.engines[0].emit(.externalVideo(true))
        factory.engines[0].emit(.externalVideo(true))
        #expect(receiverCalls(factory.engines[0]) == 0)
        #expect(!controller.isReceiverMovePending)
        #expect(controller.isExternalVideoActive)
        // A reload stages nothing: the new engine is never told.
        controller.stop()
        controller.start(role: .primary)
        await settle()
        #expect(receiverCalls(factory.engines[1]) == 0)
    }

    @Test func passiveRouteNeverArmsWithoutTransition() async {
        let (controller, factory) = makeController()
        controller.start(role: .primary)
        await settle()
        let engine = factory.engines[0]
        engine.emit(.externalVideo(true))
        #expect(receiverCalls(engine) == 0)
        // Only the viewer's own choice moves the picture.
        engine.emit(.airPlay(movable))
        controller.showVideoOnReceiver()
        #expect(receiverCalls(engine) == 1)
    }

    @Test func routeGainArmsConfirmation() async {
        let (controller, factory) = makeController()
        controller.start(role: .primary)
        await settle()
        let engine = factory.engines[0]
        // A newly observed route arms confirmation, but sets no intent and tells no engine by itself.
        controller.receiverRouteGained()
        #expect(receiverCalls(engine) == 0)
        #expect(!controller.isReceiverMovePending)
        engine.emit(.airPlay(movable))
        engine.emit(.externalVideo(true))
        #expect(receiverCalls(engine) == 1)
    }

    @Test func gainIsPerRoute() async {
        let (controller, factory) = makeController()
        controller.start(role: .primary)
        await settle()
        let engine = factory.engines[0]
        controller.receiverRouteGained()
        controller.receiverRouteLost()
        // A's confirmation, delivered late (queued KVO), must stay dropped per the round-3 fence.
        engine.emit(.externalVideo(true))
        #expect(receiverCalls(engine) == 0)
        // The next observed `externalVideo(false)` re-arms; only then does a confirmation count.
        engine.emit(.externalVideo(false))
        engine.emit(.externalVideo(true))
        #expect(receiverCalls(engine) == 1)
    }

    @Test func intentSurvivesLoadAndRecoveryEnginesBeforeTheyLoad() async {
        let (controller, factory) = makeController()
        controller.start(role: .primary)
        await settle()
        factory.engines[0].emit(.airPlay(movable))
        controller.showVideoOnReceiver()
        controller.stop()
        controller.start(role: .primary)
        await settle()
        let log = factory.engines[1].log
        #expect(receiverCalls(factory.engines[1]) == 1)
        if let r = log.firstIndex(of: "receiverVideo=true"), let l = log.firstIndex(of: "load-enter") { #expect(r < l) }
        #expect(!controller.isReceiverMovePending)  // a new engine has not reported yet
    }

    @Test func standardPolicyNeverCallsTheSetter() async {
        let (controller, factory) = makeController()
        controller.sessionPolicy = .standard
        controller.start(role: .secondary)
        await settle()
        let engine = factory.engines[0]
        engine.emit(.airPlay(movable))
        engine.emit(.externalVideo(true))
        controller.showVideoOnReceiver()
        #expect(receiverCalls(engine) == 0)
        #expect(!controller.isReceiverMovePending)
        // A newly observed route arms nothing by itself, and a confirmation without arming stays local.
        controller.receiverRouteGained()
        engine.emit(.externalVideo(true))
        #expect(receiverCalls(engine) == 0)
        controller.stop()
        controller.start(role: .secondary)
        await settle()
        #expect(receiverCalls(factory.engines[1]) == 0)
    }

    @Test func engineInternalReloadAfterMoveCausesNoSecondCall() async {
        let (controller, factory) = makeController()
        controller.start(role: .primary)
        await settle()
        let engine = factory.engines[0]
        engine.emit(.airPlay(movable))
        controller.showVideoOnReceiver()
        engine.emit(.airPlay(.none))  // both flags drop as the engine reloads at the playhead
        engine.emit(.status(.loading))
        engine.emit(.status(.playing))
        #expect(!controller.isReceiverMovePending)
        engine.emit(.airPlay(movable))  // a flag flicker on the same engine
        #expect(receiverCalls(engine) == 1)
        #expect(factory.engines.count == 1)
        #expect(controller.isReceiverMovePending)
    }

    @Test func nothingHappensWhileLocalAndCannotMove() async {
        let (controller, factory) = makeController()
        controller.start(role: .primary)
        await settle()
        factory.engines[0].emit(.airPlay(stuckLocal))
        controller.showVideoOnReceiver()
        #expect(receiverCalls(factory.engines[0]) == 0)
        controller.stop()
        controller.start(role: .primary)
        await settle()
        #expect(receiverCalls(factory.engines[1]) == 0)
    }

    @Test func routeLossWithdrawsTheIntentAndTellsTheEngine() async {
        let (controller, factory) = makeController()
        controller.start(role: .primary)
        await settle()
        factory.engines[0].emit(.airPlay(movable))
        controller.showVideoOnReceiver()
        controller.receiverRouteLost()
        #expect(receiverCalls(factory.engines[0], false) == 1)
        controller.stop()
        controller.start(role: .primary)
        await settle()
        #expect(receiverCalls(factory.engines[1]) == 0)
        // A different receiver is asked about afresh.
        factory.engines[1].emit(.airPlay(movable))
        #expect(receiverCalls(factory.engines[1]) == 0)
    }

    @Test func staleMovableReportThenStaleConfirmationStaysDropped() async {
        let (controller, factory) = makeController()
        controller.start(role: .primary)
        await settle()
        let engine = factory.engines[0]
        engine.emit(.airPlay(movable))
        controller.showVideoOnReceiver()
        controller.receiverRouteLost()
        // Receiver A's queued reports carry no receiver identity: neither may re-arm consent for the route now current.
        engine.emit(.airPlay(movable))
        engine.emit(.externalVideo(true))
        #expect(receiverCalls(engine) == 1)
        controller.stop()
        controller.start(role: .primary)
        await settle()
        #expect(receiverCalls(factory.engines[1]) == 0)
    }

    @Test func freshNativeConfirmationWithoutMovableReportRestoresIntent() async {
        let (controller, factory) = makeController()
        controller.start(role: .primary)
        await settle()
        let engine = factory.engines[0]
        engine.emit(.airPlay(movable))
        controller.showVideoOnReceiver()
        controller.receiverRouteLost()
        // Native receiver B reports .none by contract; its own confirmation follows the old route's end.
        engine.emit(.airPlay(.none))
        engine.emit(.externalVideo(false))
        engine.emit(.externalVideo(true))
        #expect(receiverCalls(engine) == 2)
        controller.stop()
        controller.start(role: .primary)
        await settle()
        #expect(receiverCalls(factory.engines[1]) == 1)
    }

    @Test func captureIsReportedToTheEngineAndNeverWithdrawsReceiverConsent() async {
        let (controller, factory) = makeController()
        controller.start(role: .primary)
        await settle()
        factory.engines[0].emit(.airPlay(movable))
        controller.showVideoOnReceiver()
        controller.setScreenMirrored(true)
        #expect(factory.engines[0].log.contains("mirrored=true"))
        #expect(receiverCalls(factory.engines[0], false) == 0)
        controller.setScreenMirrored(false)
        #expect(receiverCalls(factory.engines[0], false) == 0)
        // The consent survives a reload: the next engine is told once the receiver is movable again.
        controller.stop()
        controller.start(role: .primary)
        await settle()
        factory.engines[1].emit(.airPlay(movable))
        #expect(receiverCalls(factory.engines[1]) == 1)
    }
}
