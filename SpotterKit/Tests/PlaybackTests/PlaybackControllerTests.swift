import Foundation
import SpotterModels
import Testing
@testable import Playback

@MainActor
struct PlaybackControllerTests {
    private func makeController(
        _ factory: FakeEngineFactory, keys: [String] = ["a", "b"]
    ) -> PlaybackController {
        let queue = PlaybackQueue(candidates: keys.map(PlaybackFixtures.candidate), selected: PlaybackFixtures.id(keys[0]))!
        let request = PlaybackRequest(game: PlaybackFixtures.game(), kind: .broadcast, queue: queue)
        return PlaybackController(request: request, engineFactory: factory.make)
    }

    @Test func initIsLazyStartCreatesOneStopReleasesRestartCreatesNew() async {
        let factory = FakeEngineFactory()
        let controller = makeController(factory)
        #expect(factory.engines.isEmpty)
        #expect(controller.wantsToPlay)
        #expect(controller.status == .idle)

        controller.start(role: .primary)
        await settle()
        #expect(factory.engines.count == 1)
        #expect(factory.engines[0].loadCount == 1)
        #expect(factory.engines[0].lastRole == .primary)
        #expect(factory.engines[0].lastAutoplay == true)

        controller.stop()
        controller.stop()
        #expect(factory.engines[0].stopCount == 1)
        #expect(controller.status == .idle)
        #expect(!controller.wantsToPlay)

        controller.start(role: .secondary)
        await settle()
        #expect(factory.engines.count == 2)
        #expect(factory.engines[1].lastRole == .secondary)
        #expect(controller.wantsToPlay)
    }

    @Test func startThenImmediateStopNeverLoads() async {
        let factory = FakeEngineFactory()
        let controller = makeController(factory)
        controller.start(role: .primary)
        controller.stop()
        await settle()
        #expect(factory.engines.count == 1)
        #expect(factory.engines[0].loadCount == 0)
        #expect(factory.engines[0].stopCount == 1)
        #expect(controller.status == .idle)
    }

    @Test func subscribesBeforeLoad() async {
        let factory = FakeEngineFactory()
        let controller = makeController(factory)
        controller.start(role: .primary)
        await settle()
        #expect(factory.engines[0].handlerInstalledOnLoadEntry)
        #expect(factory.engines[0].log.first == "onEvent=set")
    }

    @Test func volumeIsSetBeforeAutoplay() async {
        let factory = FakeEngineFactory()
        let controller = makeController(factory)
        controller.setVolume(0)
        controller.start(role: .secondary)
        await settle()
        let log = factory.engines[0].log
        let volumeIndex = log.firstIndex(of: "volume=0.0")
        let loadIndex = log.firstIndex(of: "load-enter")
        #expect(volumeIndex != nil && loadIndex != nil && volumeIndex! < loadIndex!)
        #expect(controller.isMuted)
    }

    @Test func tagIsOpaqueAndSetPerEngine() async {
        let factory = FakeEngineFactory()
        let controller = makeController(factory)
        controller.start(role: .primary)
        await settle()
        #expect(factory.tags.count == 1)
        #expect(!factory.tags[0].contains("example.invalid"))
    }

    @Test func closingDuringLoadStopsOnceAndDropsLateEvents() async {
        let factory = FakeEngineFactory()
        factory.behavior = .gated
        let controller = makeController(factory)
        controller.start(role: .primary)
        await settle()
        let fake = factory.engines[0]
        let attempt = fake.lastAttemptID!
        controller.stop()
        #expect(fake.stopCount == 1)
        fake.emit(.status(.playing), attempt: attempt)
        fake.emit(.failed(.refused), attempt: attempt)
        fake.releaseGate()
        await settle()
        #expect(controller.status == .idle)
        #expect(controller.problem == nil)
        #expect(fake.stopCount == 1)
    }

    @Test func supersededLoadCannotChangeSuccessor() async {
        let factory = FakeEngineFactory()
        factory.behavior = .gated
        let controller = makeController(factory)
        controller.start(role: .primary)
        await settle()
        let first = factory.engines[0]
        let firstAttempt = first.lastAttemptID!
        controller.start(role: .primary)
        await settle()
        let second = factory.engines[1]
        #expect(first.stopCount == 1)
        first.emit(.failed(.refused), attempt: firstAttempt)
        first.emit(.status(.ended), attempt: firstAttempt)
        #expect(controller.problem == nil)
        #expect(controller.status == .loading)
        second.emit(.status(.playing))
        #expect(controller.status == .playing)
        first.releaseGate()
        await settle()
        #expect(controller.status == .playing)
        #expect(second.stopCount == 0)
    }

    @Test func cancelIsNotAProblem() async {
        let factory = FakeEngineFactory()
        factory.behavior = .failing(CancellationError())
        let controller = makeController(factory)
        controller.start(role: .primary)
        await settle()
        #expect(controller.problem == nil)
        #expect(controller.status != .failed)
    }

    @Test func failedAndEndedEnginesAreStopped() async {
        let factory = FakeEngineFactory()
        let controller = makeController(factory)
        controller.start(role: .primary)
        await settle()
        factory.engines[0].emit(.failed(.refused))
        #expect(controller.status == .failed)
        #expect(controller.problem == .refused)
        #expect(controller.isTerminal)
        #expect(factory.engines[0].stopCount == 1)

        controller.start(role: .primary)
        await settle()
        factory.engines[1].emit(.status(.ended))
        #expect(controller.status == .ended)
        #expect(controller.isTerminal)
        #expect(factory.engines[1].stopCount == 1)
        #expect(controller.surfaceEngine == nil)
    }

    @Test func loadThrowFailsOncePerAttemptWithFixedProblem() async {
        let factory = FakeEngineFactory()
        factory.behavior = .failing(URLError(.cannotFindHost))
        let controller = makeController(factory)
        controller.start(role: .primary)
        await settle()
        #expect(controller.status == .failed)
        #expect(controller.problem == .unsupported)
        #expect(factory.engines[0].stopCount == 1)
        // A late duplicate failure event for the same attempt does not change or re-stop anything.
        factory.engines[0].emit(.failed(.refused))
        #expect(controller.problem == .unsupported)
        #expect(factory.engines[0].stopCount == 1)
    }

    @Test func typedProblemFromLoadIsPreserved() async {
        let factory = FakeEngineFactory()
        factory.behavior = .failing(PlaybackProblem.connectionLimit)
        let controller = makeController(factory)
        controller.start(role: .primary)
        await settle()
        #expect(controller.problem == .connectionLimit)
        #expect(controller.isTerminal)
    }

    @Test func transientUnavailableIsNotTerminalButStopsTheEngine() async {
        let factory = FakeEngineFactory()
        let controller = makeController(factory)
        controller.start(role: .primary)
        await settle()
        factory.engines[0].emit(.failed(.unavailable))
        #expect(controller.problem == .unavailable)
        #expect(!controller.isTerminal)
        #expect(factory.engines[0].stopCount == 1)
    }

    @Test func factoryFailureIsSafe() async {
        let factory = FakeEngineFactory()
        factory.failure = URLError(.badURL)
        let controller = makeController(factory)
        controller.start(role: .primary)
        await settle()
        #expect(controller.status == .failed)
        #expect(controller.problem == .unsupported)
        #expect(controller.isTerminal)
        #expect(factory.engines.isEmpty)
        controller.stop()
        #expect(controller.status == .idle)
    }

    @Test func deinitStopsEngine() async {
        let factory = FakeEngineFactory()
        factory.behavior = .gated
        weak var weakController: PlaybackController?
        weak var weakFake: FakePlaybackEngine?
        var fake: FakePlaybackEngine?
        do {
            let controller = makeController(factory)
            weakController = controller
            controller.start(role: .primary)
            await settle()
            fake = factory.engines[0]
            weakFake = fake
        }
        #expect(weakController == nil)
        #expect(fake?.stopCount == 1)
        fake?.releaseGate()
        await settle()
        fake = nil
        factory.engines.removeAll()
        await settle()
        #expect(weakFake == nil)
    }

    @Test func suspendDisplaysPausedAndPreservesIntent() async {
        let factory = FakeEngineFactory()
        let controller = makeController(factory)
        controller.start(role: .primary)
        await settle()
        factory.engines[0].emit(.status(.playing))
        controller.suspend()
        #expect(factory.engines[0].stopCount == 1)
        #expect(controller.status == .paused)
        #expect(controller.wantsToPlay)
        controller.resume(role: .primary)
        await settle()
        #expect(factory.engines.count == 2)
        // Resuming with an unchanged active role while loaded is a no-op.
        controller.resume(role: .primary)
        await settle()
        #expect(factory.engines.count == 2)
    }

    @Test func suspendRetainsTerminalUI() async {
        let factory = FakeEngineFactory()
        let controller = makeController(factory)
        controller.start(role: .primary)
        await settle()
        factory.engines[0].emit(.failed(.rateLimited))
        controller.suspend()
        #expect(controller.status == .failed)
        controller.resume(role: .primary)
        await settle()
        #expect(factory.engines.count == 1)
    }

    @Test func pauseClearsIntentAndPlayRestoresIt() async {
        let factory = FakeEngineFactory()
        let controller = makeController(factory)
        controller.start(role: .primary)
        await settle()
        controller.pause()
        #expect(!controller.wantsToPlay)
        #expect(factory.engines[0].pauseCount == 1)
        controller.play()
        #expect(controller.wantsToPlay)
        #expect(factory.engines[0].playCount == 1)
    }

    @Test func pauseDuringLoadPausesOnCompletion() async {
        let factory = FakeEngineFactory()
        factory.behavior = .gated
        let controller = makeController(factory)
        controller.start(role: .primary)
        await settle()
        controller.pause()
        factory.engines[0].releaseGate()
        await settle()
        #expect(factory.engines[0].pauseCount >= 1)
    }

    @Test func fakeSurfaceHasNoEngine() async {
        let factory = FakeEngineFactory()
        let controller = makeController(factory)
        controller.start(role: .primary)
        await settle()
        #expect(controller.surfaceEngine == nil)
        #expect(controller.usesPreviewDriver)
    }

    @Test func nextStreamAndCandidateTrackTheQueue() {
        let factory = FakeEngineFactory()
        let controller = makeController(factory, keys: ["a", "b"])
        #expect(controller.currentCandidate.id == PlaybackFixtures.id("a"))
        #expect(controller.hasNextStream)
        let single = makeController(factory, keys: ["a"])
        #expect(!single.hasNextStream)
    }
}
