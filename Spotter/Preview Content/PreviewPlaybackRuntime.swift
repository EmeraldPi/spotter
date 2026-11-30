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
    static func preview(
        scenario: PlaybackDemoScenario? = nil, singlePolicy: PlaybackSessionPolicy = .standard
    ) -> PlaybackCoordinator {
        let behavior: PreviewPlaybackEngine.Behavior
        switch scenario {
        case .reconnecting: behavior = .reconnects
        case .error: behavior = .fails(.refused)
        case .connectionLimit: behavior = .fails(.connectionLimit)
        case .tracks: behavior = .withTracks
        case .airplayLocal: behavior = .airPlayLocal
        case .airplayMovable: behavior = .airPlayMovable
        case .single, .replacement, nil: behavior = .plays
        }
        let factory: @MainActor (PlaybackRequest) -> PlaybackController = {
            // A "Limited" demo channel always hits the provider connection cap, whatever the scenario.
            let limited = $0.queue.current.channel.name.hasPrefix("Limited")
            return PlaybackController(
                request: $0,
                engineFactory: { _ in PreviewPlaybackEngine(behavior: limited ? .fails(.connectionLimit) : behavior) })
        }
        return PlaybackCoordinator(
            runtime: PreviewPlaybackRuntime(), multiview: MultiviewSession(controllerFactory: factory),
            controllerFactory: factory, requiresValidation: false, singlePolicy: singlePolicy)
    }
}
#endif
