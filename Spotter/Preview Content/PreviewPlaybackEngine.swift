#if DEBUG
import Foundation
import Playback

/// A demo engine: touches no network, audio session or AetherEngine. Its behavior is scripted per scenario.
@MainActor
final class PreviewPlaybackEngine: PlaybackEngineDriving {
    enum Behavior {
        case plays
        /// Fails with a transient problem so the controller shows "Reconnecting…".
        case reconnects
        case fails(PlaybackProblem)
    }

    var onEvent: (@MainActor (UUID, PlaybackEngineEvent) -> Void)?
    var volume: Float = 1
    private let behavior: Behavior

    init(behavior: Behavior = .plays) { self.behavior = behavior }

    func load(_ candidate: PlaybackCandidate, role: PlaybackOutputRole, autoplay: Bool, attemptID: UUID) async throws {
        switch behavior {
        case .plays: onEvent?(attemptID, .status(autoplay ? .playing : .paused))
        case .reconnects: throw PlaybackProblem.unavailable
        case .fails(let problem): throw problem
        }
    }

    func retryLiveSourceRecovery() -> Bool { false }
    func play() {}
    func pause() {}
    func stop() {}
}
#endif
