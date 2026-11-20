#if DEBUG
import Foundation
import Playback

/// Demo and test-host runtime: no audio session, no idle-timer changes, no observers.
@MainActor
final class PreviewPlaybackRuntime: PlaybackRuntimeManaging {
    var onEvent: (@MainActor (PlaybackRuntimeEvent) -> Void)?
    func setDemand(keepsScreenAwake: Bool, needsAudio: Bool) async throws {}
    func clearDemand() {}
    func startObserving() {}
    func stopObserving() {}
}

extension PlaybackCoordinator {
    /// A coordinator that uses fake engines and a no-op runtime and never constructs production services.
    static func preview() -> PlaybackCoordinator {
        let factory: @MainActor (PlaybackRequest) -> PlaybackController = {
            PlaybackController(request: $0, engineFactory: { _ in PreviewPlaybackEngine() })
        }
        return PlaybackCoordinator(
            runtime: PreviewPlaybackRuntime(), multiview: MultiviewSession(controllerFactory: factory),
            controllerFactory: factory, requiresValidation: false)
    }
}
#endif
