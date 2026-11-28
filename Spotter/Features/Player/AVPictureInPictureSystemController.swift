import AVFoundation
import AVKit
import AetherEngine
import Foundation
import Playback

/// The real system binding for one picture source. It watches `isPictureInPicturePossible` for its whole lifetime
/// (the native layer's possibility changes without any status change) and forwards the delegate callbacks. The
/// only app file that imports AetherEngine, for the software route's `SoftwarePiPSource`.
@MainActor
final class AVPictureInPictureSystemController: NSObject, PlayerPiPSystemControlling {
    private let controller: AVPictureInPictureController
    private var possibleObservation: NSKeyValueObservation?
    var events: (@MainActor (PlayerPiPSystemEvent) -> Void)?

    var isPictureInPicturePossible: Bool { controller.isPictureInPicturePossible }
    var isPictureInPictureActive: Bool { controller.isPictureInPictureActive }

    init?(source: PlaybackPictureSource) {
        let built: AVPictureInPictureController?
        switch source {
        case .playerLayer(let layer):
            built = AVPictureInPictureController(contentSource: .init(playerLayer: layer))
        case .sampleBuffer(let software):
            built = software.makePictureInPictureController()
        }
        guard let built else { return nil }
        controller = built
        super.init()
        controller.canStartPictureInPictureAutomaticallyFromInline = true
        controller.delegate = self
        possibleObservation = controller.observe(\.isPictureInPicturePossible, options: [.initial, .new]) {
            [weak self] _, change in
            guard let possible = change.newValue else { return }
            MainActorDelivery.run { [weak self] in self?.events?(.possibleChanged(possible)) }
        }
    }

    func start() { controller.startPictureInPicture() }
    func stop() { controller.stopPictureInPicture() }

    /// Drops the observation and the delegate; nothing from this controller is delivered afterwards.
    func invalidate() {
        possibleObservation?.invalidate()
        possibleObservation = nil
        controller.delegate = nil
        events = nil
    }
}

extension AVPictureInPictureSystemController: AVPictureInPictureControllerDelegate {
    nonisolated func pictureInPictureControllerWillStartPictureInPicture(_ controller: AVPictureInPictureController) {
        MainActorDelivery.run { self.events?(.willStart) }
    }

    nonisolated func pictureInPictureControllerDidStartPictureInPicture(_ controller: AVPictureInPictureController) {
        MainActorDelivery.run { self.events?(.didStart) }
    }

    nonisolated func pictureInPictureControllerDidStopPictureInPicture(_ controller: AVPictureInPictureController) {
        MainActorDelivery.run { self.events?(.didStop) }
    }

    nonisolated func pictureInPictureController(
        _ controller: AVPictureInPictureController,
        failedToStartPictureInPictureWithError error: any Error
    ) {
        MainActorDelivery.run { self.events?(.failedToStart) }
    }

    nonisolated func pictureInPictureController(
        _ controller: AVPictureInPictureController,
        restoreUserInterfaceForPictureInPictureStopWithCompletionHandler completionHandler:
            @escaping @Sendable (Bool) -> Void
    ) {
        MainActorDelivery.run {
            if let events = self.events {
                events(.restoreUI(completion: { completionHandler($0) }))
            } else {
                completionHandler(true)
            }
        }
    }
}
