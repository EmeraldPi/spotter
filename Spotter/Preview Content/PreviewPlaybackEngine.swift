#if DEBUG
import Foundation
import Playback

/// A demo engine: "plays" immediately and touches no network, audio session or AetherEngine.
@MainActor
final class PreviewPlaybackEngine: PlaybackEngineDriving {
    var onEvent: (@MainActor (UUID, PlaybackEngineEvent) -> Void)?
    var volume: Float = 1

    func load(_ candidate: PlaybackCandidate, role: PlaybackOutputRole, autoplay: Bool, attemptID: UUID) async throws {
        onEvent?(attemptID, .status(autoplay ? .playing : .paused))
    }

    func retryLiveSourceRecovery() -> Bool { false }
    func play() {}
    func pause() {}
    func stop() {}
}
#endif
