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
}
