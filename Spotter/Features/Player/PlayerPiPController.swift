import Foundation
import Observation
import Playback

/// Binds the full-screen player's current picture source to the system's Picture in Picture controller.
///
/// A source can be replaced under a live window (nil → native, native → software, any reload), and the native
/// layer's possibility changes without a status change. So `sync()` runs on every `pictureSourceRevision`, rebuilds
/// the system controller on a changed source identity, and every delegate callback is fenced by the identity of the
/// controller that sent it: an old controller's late `didStop` can never clear a newer window.
@MainActor @Observable
final class PlayerPiPController {
    private(set) var isPossible = false
    private(set) var isActive = false

    @ObservationIgnored private let controller: PlaybackController
    @ObservationIgnored private let coordinator: PlaybackCoordinator
    @ObservationIgnored private let makeSystem: (PlaybackPictureSource) -> (any PlayerPiPSystemControlling)?
    @ObservationIgnored private var system: (any PlayerPiPSystemControlling)?
    @ObservationIgnored private var sourceIdentity: ObjectIdentifier?

    init(
        controller: PlaybackController, coordinator: PlaybackCoordinator,
        makeSystem: @escaping (PlaybackPictureSource) -> (any PlayerPiPSystemControlling)?
    ) {
        self.controller = controller
        self.coordinator = coordinator
        self.makeSystem = makeSystem
    }

    /// Call on every `pictureSourceRevision` change (and once at appearance).
    func sync() {
        let source = controller.pictureSource
        let identity = source?.identity
        guard identity != sourceIdentity else { return }
        retireCurrent()
        sourceIdentity = identity
        guard let source, let built = makeSystem(source) else { return }
        let key = ObjectIdentifier(built)
        built.events = { [weak self] event in self?.receive(event, from: key) }
        system = built
        update(possible: built.isPictureInPicturePossible)
    }

    func toggle() {
        guard let system else { return }
        if isActive || system.isPictureInPictureActive { system.stop() } else if system.isPictureInPicturePossible { system.start() }
    }

    /// Ends the window and releases the controller (the player is closing).
    func stop() {
        retireCurrent()
        sourceIdentity = nil
    }

    private func retireCurrent() {
        guard let old = system else {
            update(possible: false)
            return
        }
        system = nil
        old.events = nil
        let wasActive = isActive || old.isPictureInPictureActive
        if wasActive {
            // The window is going away: the coordinator hears it is inactive before the replacement exists.
            reportActive(false)
            old.stop()
        }
        (old as? AVPictureInPictureSystemController)?.invalidate()
        update(possible: false)
    }

    private func receive(_ event: PlayerPiPSystemEvent, from key: ObjectIdentifier) {
        guard let system, ObjectIdentifier(system) == key else { return }  // identity fence
        switch event {
        case .possibleChanged(let possible):
            update(possible: possible)
        case .willStart:
            reportActive(true)  // before the transition, per the engine's contract
        case .didStart:
            reportActive(true)
        case .didStop, .failedToStart:
            reportActive(false)
        case .restoreUI(let completion):
            completion(true)
        }
    }

    private func update(possible: Bool) {
        if isPossible != possible { isPossible = possible }
    }

    private func reportActive(_ active: Bool) {
        if isActive != active { isActive = active }
        coordinator.setPictureInPictureActive(singleID: controller.id, active: active)
    }
}
