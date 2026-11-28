import AVFoundation
import Foundation
import Playback
import SpotterModels
import Testing
@testable import Spotter

/// A scriptable system controller. `lastHandler` keeps the closure it was last given, so a test can deliver a
/// callback from a controller the binding has already retired (the real AVKit may do exactly that).
@MainActor
final class FakePiPSystem: PlayerPiPSystemControlling {
    var isPictureInPicturePossible = false
    var isPictureInPictureActive = false
    private(set) var startCount = 0
    private(set) var stopCount = 0
    private(set) var invalidateCount = 0
    private(set) var lastHandler: (@MainActor (PlayerPiPSystemEvent) -> Void)?
    var events: (@MainActor (PlayerPiPSystemEvent) -> Void)? {
        didSet { if let events { lastHandler = events } }
    }

    func start() { startCount += 1 }
    func stop() { stopCount += 1 }
    func invalidate() { invalidateCount += 1 }
    /// Delivers like the real controller's delegate shims: through `MainActorDelivery`, never around it.
    func fire(_ event: PlayerPiPSystemEvent) { MainActorDelivery.run { self.events?(event) } }
    func fireEvenIfRetired(_ event: PlayerPiPSystemEvent) { lastHandler?(event) }
}

@MainActor
@Suite struct PlayerPiPControllerTests {
    typealias F = PlaybackAppFixtures

    private final class Built {
        var systems: [FakePiPSystem] = []
    }

    private struct Rig {
        let env: PlaybackEnv
        let single: PlaybackController
        let engine: FakePlaybackEngine
        let pip: PlayerPiPController
        let built: Built
    }

    private func rig() async -> Rig {
        let env = PlaybackEnv(singlePolicy: .pictureInPicture, clock: ManualPlaybackClock())
        env.ready()
        await env.coordinator.play(F.request("s1"))
        await settle()
        let single = env.coordinator.singlePlayer!
        let engine = env.hub.engines[0]
        engine.emit(.status(.playing))
        let built = Built()
        let pip = PlayerPiPController(
            controller: single, coordinator: env.coordinator,
            makeSystem: { _ in
                let system = FakePiPSystem()
                built.systems.append(system)
                return system
            })
        return Rig(env: env, single: single, engine: engine, pip: pip, built: built)
    }

    private func layer() -> PlaybackPictureSource { .playerLayer(AVPlayerLayer()) }

    @Test func nilToNativeSourceBecomesPossibleWithoutStatusChange() async {
        let rig = await rig()
        rig.pip.sync()
        #expect(rig.built.systems.isEmpty)
        rig.engine.pictureSource = layer()
        rig.engine.emit(.pictureSourceChanged)  // identity changed; no status event at all
        rig.pip.sync()
        #expect(rig.built.systems.count == 1)
        #expect(!rig.pip.isPossible)
        rig.built.systems[0].isPictureInPicturePossible = true
        rig.built.systems[0].fire(.possibleChanged(true))
        #expect(rig.pip.isPossible)
    }

    @Test func sameIdentityDoesNotRebuild() async {
        let rig = await rig()
        rig.engine.pictureSource = layer()
        rig.engine.emit(.pictureSourceChanged)
        rig.pip.sync()
        rig.pip.sync()
        rig.pip.sync()
        #expect(rig.built.systems.count == 1)
    }

    @Test func replacementStopsOldFirstAndReportsInactive() async {
        let rig = await rig()
        rig.engine.pictureSource = layer()
        rig.engine.emit(.pictureSourceChanged)
        rig.pip.sync()
        let first = rig.built.systems[0]
        first.isPictureInPictureActive = true
        first.fire(.willStart)
        #expect(rig.single.isPictureInPictureActive)
        rig.engine.pictureSource = layer()
        rig.engine.emit(.pictureSourceChanged)
        rig.pip.sync()
        #expect(first.stopCount == 1)
        #expect(first.invalidateCount == 1)
        #expect(rig.built.systems[1].invalidateCount == 0)
        #expect(!rig.single.isPictureInPictureActive)
        #expect(!rig.pip.isActive)
        #expect(rig.built.systems.count == 2)
    }

    @Test func staleDidStopFromReplacedControllerIsIgnored() async {
        let rig = await rig()
        rig.engine.pictureSource = layer()
        rig.engine.emit(.pictureSourceChanged)
        rig.pip.sync()
        let first = rig.built.systems[0]
        rig.engine.pictureSource = layer()
        rig.engine.emit(.pictureSourceChanged)
        rig.pip.sync()
        let second = rig.built.systems[1]
        second.fire(.willStart)
        #expect(rig.single.isPictureInPictureActive)
        first.fireEvenIfRetired(.didStop)  // a late callback from the replaced controller
        first.fireEvenIfRetired(.failedToStart)
        #expect(rig.single.isPictureInPictureActive)
        #expect(rig.pip.isActive)
    }

    @Test func willStartSetsActiveBeforeTransition() async {
        let rig = await rig()
        rig.engine.pictureSource = layer()
        rig.engine.emit(.pictureSourceChanged)
        rig.pip.sync()
        #expect(!rig.single.isPictureInPictureActive)
        rig.built.systems[0].fire(.willStart)  // through the real delivery helper, no await before the assertion
        #expect(rig.single.isPictureInPictureActive)  // set synchronously, before didStart and any later turn
        #expect(rig.env.hub.engines[0].pipLog.last == "pip=true")
        rig.built.systems[0].fire(.didStart)
        #expect(rig.single.isPictureInPictureActive)
    }

    @Test func failedStartClearsActive() async {
        let rig = await rig()
        rig.engine.pictureSource = layer()
        rig.engine.emit(.pictureSourceChanged)
        rig.pip.sync()
        rig.built.systems[0].fire(.willStart)
        rig.built.systems[0].fire(.failedToStart)
        #expect(!rig.single.isPictureInPictureActive)
        #expect(!rig.pip.isActive)
    }

    @Test func exitStaysEnabledWhileActiveEvenIfNotPossible() async {
        let rig = await rig()
        rig.engine.pictureSource = layer()
        rig.engine.emit(.pictureSourceChanged)
        rig.pip.sync()
        rig.built.systems[0].fire(.possibleChanged(true))
        rig.built.systems[0].fire(.willStart)
        rig.built.systems[0].fire(.possibleChanged(false))
        let state = PlayerPiPButtonState.make(isPossible: rig.pip.isPossible, isActive: rig.pip.isActive)
        #expect(state.value == "Exit")
        #expect(state.isEnabled)
    }

    @Test func mainThreadDeliveryRunsInlineSoWillStartBeatsBackgroundContext() async {
        let rig = await rig()
        rig.engine.pictureSource = layer()
        rig.engine.emit(.pictureSourceChanged)
        rig.pip.sync()
        // An automatic inline start: willStart, then the scene goes to the background, with no turn in between.
        rig.built.systems[0].fire(.willStart)
        rig.env.context(.games, .background)
        #expect(rig.engine.stopCount == 0)  // still eligible: PiP was already active
        #expect(rig.single.isPictureInPictureActive)
    }

    @Test func offMainDeliveryFallsBackToAMainActorTask() async {
        final class Flag: @unchecked Sendable { var count = 0 }  // written on the main actor, read after it ran
        let box = Flag()
        await withCheckedContinuation { continuation in
            Thread.detachNewThread {
                MainActorDelivery.run {
                    box.count += 1  // runs on the main actor
                    continuation.resume()
                }
            }
        }
        #expect(box.count == 1)
    }
}
