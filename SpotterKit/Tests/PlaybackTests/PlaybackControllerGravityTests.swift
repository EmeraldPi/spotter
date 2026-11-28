import Foundation
import SpotterModels
import Testing
@testable import Playback

@MainActor
struct PlaybackControllerGravityTests {
    private struct Rig {
        let controller: PlaybackController
        let factory: FakeEngineFactory
        let clock: ManualPlaybackClock
    }

    private func makeRig() -> Rig {
        let factory = FakeEngineFactory()
        let clock = ManualPlaybackClock()
        let queue = PlaybackQueue(
            candidates: ["a", "b"].map(PlaybackFixtures.candidate), selected: PlaybackFixtures.id("a"))!
        let request = PlaybackRequest(game: PlaybackFixtures.game(), kind: .broadcast, queue: queue)
        let controller = PlaybackController(request: request, engineFactory: factory.make, timing: clock.timing)
        return Rig(controller: controller, factory: factory, clock: clock)
    }

    private func startPlaying(_ rig: Rig) async {
        rig.controller.start(role: .primary)
        await settle()
        rig.factory.engines[0].emit(.status(.playing))
    }

    private func resetsBeforeLoad(_ engine: FakePlaybackEngine) -> Bool {
        guard let reset = engine.log.firstIndex(of: "gravity=fit"), let load = engine.log.firstIndex(of: "load-enter")
        else { return false }
        return reset < load
    }

    @Test func gravityAppliesLiveWithoutReload() async {
        let rig = makeRig()
        await startPlaying(rig)
        let engine = rig.factory.engines[0]
        #expect(rig.controller.videoGravity == .fit)
        rig.controller.setVideoGravity(.fill)
        #expect(rig.controller.videoGravity == .fill)
        #expect(engine.log.last == "gravity=fill")
        #expect(engine.loadCount == 1)
        #expect(rig.factory.engines.count == 1)
        // An equal write is not forwarded again.
        rig.controller.setVideoGravity(.fill)
        #expect(engine.log.filter { $0 == "gravity=fill" }.count == 1)
    }

    @Test func userLoadsResetToFit() async {
        let rig = makeRig()
        await startPlaying(rig)
        rig.controller.setVideoGravity(.fill)
        #expect(rig.controller.tryNextStream())
        await settle()
        #expect(rig.controller.videoGravity == .fit)
        #expect(resetsBeforeLoad(rig.factory.engines[1]))
    }

    @Test func recoveryFreshLoadResetsToFit() async {
        let rig = makeRig()
        await startPlaying(rig)
        let engine = rig.factory.engines[0]
        rig.controller.setVideoGravity(.fill)
        engine.emit(.liveSourceReset)  // retryResult is false: the retained retry fails, a fresh load follows
        await rig.clock.advance(by: 1)
        #expect(rig.factory.engines.count == 2)
        #expect(rig.controller.videoGravity == .fit)
        #expect(resetsBeforeLoad(rig.factory.engines[1]))
    }

    @Test func retainedRetryKeepsFill() async {
        let rig = makeRig()
        await startPlaying(rig)
        let engine = rig.factory.engines[0]
        engine.retryResult = true
        rig.controller.setVideoGravity(.fill)
        engine.emit(.liveSourceReset)
        await rig.clock.advance(by: 1)
        engine.emit(.status(.playing))
        await settle()
        #expect(rig.factory.engines.count == 1)
        #expect(rig.controller.videoGravity == .fill)
        #expect(!engine.log.contains("gravity=fit"))
    }

    @Test func backgroundResumeLoadResetsToFit() async {
        let rig = makeRig()
        await startPlaying(rig)
        rig.controller.setVideoGravity(.fill)
        rig.controller.suspend()
        rig.controller.resume(role: .primary)
        await settle()
        #expect(rig.factory.engines.count == 2)
        #expect(rig.controller.videoGravity == .fit)
        #expect(resetsBeforeLoad(rig.factory.engines[1]))
    }

    @Test func fitNeverCallsTheEngine() async {
        // `.standard` engines (tiles, tvOS) never see a gravity call unless a Fill is being undone.
        let rig = makeRig()
        await startPlaying(rig)
        #expect(rig.controller.tryNextStream())
        await settle()
        for engine in rig.factory.engines { #expect(!engine.log.contains { $0.hasPrefix("gravity=") }) }
    }
}
