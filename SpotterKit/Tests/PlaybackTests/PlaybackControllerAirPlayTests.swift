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

    // MARK: Automatic move to the receiver (Task 4 Phase 1, AM2)

    private let movable = PlaybackAirPlayState(pictureStaysLocal: true, pictureCanMoveToReceiver: true)
    private let stuckLocal = PlaybackAirPlayState(pictureStaysLocal: true, pictureCanMoveToReceiver: false)
    private func receiverCalls(_ engine: FakePlaybackEngine) -> Int { engine.log.filter { $0 == "receiverVideo=true" }.count }

    @Test func movablePictureMovesOnceAutomatically() async {
        let (controller, factory) = makeController()
        controller.start(role: .primary)
        await settle()
        let engine = factory.engines[0]
        engine.emit(.airPlay(movable))
        #expect(receiverCalls(engine) == 1)
        #expect(controller.isReceiverMovePending)
        engine.emit(.airPlay(movable))
        engine.emit(.airPlay(stuckLocal))
        engine.emit(.airPlay(movable))
        #expect(receiverCalls(engine) == 1)
        controller.showVideoOnReceiver()
        #expect(receiverCalls(engine) == 1)
    }

    @Test func intentSurvivesLoadAndRecoveryEngines() async {
        let (controller, factory) = makeController()
        controller.start(role: .primary)
        await settle()
        factory.engines[0].emit(.airPlay(movable))
        controller.stop()
        controller.start(role: .primary)
        await settle()
        let log = factory.engines[1].log
        #expect(receiverCalls(factory.engines[1]) == 1)
        if let r = log.firstIndex(of: "receiverVideo=true"), let l = log.firstIndex(of: "load-enter") { #expect(r < l) }
        #expect(!controller.isReceiverMovePending)  // the new engine has no picture-can-move report yet
    }

    @Test func standardPolicyNeverCallsTheSetter() async {
        let (controller, factory) = makeController()
        controller.sessionPolicy = .standard
        controller.start(role: .secondary)
        await settle()
        let engine = factory.engines[0]
        engine.emit(.airPlay(movable))
        controller.showVideoOnReceiver()
        #expect(receiverCalls(engine) == 0)
        #expect(!controller.isReceiverMovePending)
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
        engine.emit(.airPlay(.none))   // both flags drop as the engine reloads at the playhead
        engine.emit(.status(.loading))
        engine.emit(.status(.playing))
        #expect(!controller.isReceiverMovePending)  // flags dropped
        engine.emit(.airPlay(movable)) // a flag flicker on the same engine
        #expect(receiverCalls(engine) == 1)
        #expect(factory.engines.count == 1)
        #expect(controller.isReceiverMovePending)  // sent to this engine and still reported movable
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

    @Test func ownExternalPlaybackSetsTheIntentForLaterEngines() async {
        let (controller, factory) = makeController()
        controller.start(role: .primary)
        await settle()
        factory.engines[0].emit(.externalVideo(true))
        #expect(receiverCalls(factory.engines[0]) == 1)
        controller.stop()
        controller.start(role: .primary)
        await settle()
        #expect(receiverCalls(factory.engines[1]) == 1)
    }
}
